"""Classifier and snapshot-parser contracts over the host's real provider module.

No credentials, network or model downloads: provider calls are patched.
"""
from contextlib import ExitStack
import importlib
import importlib.util
import json
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

APP = Path(__file__).resolve().parents[1]
HOST = Path(os.environ.get('OMEGACLAW_HOST_ROOT') or APP.parents[2] / 'repos/OmegaClaw-Core')
_scope = ExitStack()
llm = classifiers = persistence_helpers = None


# Loads the host's provider module as lib_llm_ext and MetaMo's host modules, with
# sys.path and sys.modules changes undone when this test module finishes.
# Example: after setUpModule(), classifiers.transport() is the host's lib_llm_ext.
def setUpModule():
    global llm, classifiers, persistence_helpers
    _scope.enter_context(patch.object(sys, 'path', [str(APP / 'host'), *sys.path]))
    _scope.enter_context(patch.dict(sys.modules))
    with patch('dotenv.load_dotenv'):
        spec = importlib.util.spec_from_file_location('lib_llm_ext', HOST / 'lib_llm_ext.py')
        llm = importlib.util.module_from_spec(spec)
        sys.modules['lib_llm_ext'] = llm
        spec.loader.exec_module(llm)
    classifiers = importlib.import_module('provider_classifiers')
    persistence_helpers = importlib.import_module('persistence_helpers')


# Example: tearDownModule() restores sys.path and sys.modules.
def tearDownModule():
    _scope.close()


PAYLOAD = ('MOTIVOS_STATE_V1 time:2026-09-24 G:((goal progress 0.4)) AG:((anti-goal harm 0.8)) '
           'M:((modulator urgency 0.2)) S:((self-metric resource_usage 0.3))')


class ProviderClassifiersTest(unittest.TestCase):
    # The confirmation classifier reaches the host's ASICloud provider once.
    # Example: chat returns '{"score":0.9}' -> 0.9
    def test_asicloud_routing(self):
        provider = llm._get_provider('ASICloud')
        with patch.object(provider, 'chat', return_value='{"score":0.9}') as chat, \
                patch.dict('os.environ', {'ASI_API_KEY': 'test-only'}):
            self.assertEqual(classifiers.executionConfirmationScore('ASICloud', 'Proceed', 'Read file'), .9)
            self.assertEqual(chat.call_count, 1)
            self.assertIn('Read file', chat.call_args.kwargs['content'])

    # Anything but a lone finite score in [0, 1] gives 0. Example: '{"score":2}' -> 0
    def test_confirmation_invalid(self):
        for response in ('', 'yes', '{"score":true}', '{"score":2}', '{"score":NaN}', '{"score":0.9,"score":0}',
                         '{"score":0.9,"extra":1}', '```json\n{"score":1}\n```'):
            with self.subTest(response=response), patch.object(llm, 'callProvider', return_value=response):
                self.assertEqual(classifiers.executionConfirmationScore('ASICloud', 'go', 'task'), 0)

    # Empty or oversized input never calls the provider. Example: ('yes', '') -> 0
    def test_empty_inputs_skip_provider(self):
        with patch.object(llm, 'callProvider') as call:
            self.assertEqual(classifiers.executionConfirmationScore('ASICloud', 'yes', ''), 0)
            self.assertEqual(classifiers.extractSemantics('ASICloud', ''), '()')
            self.assertEqual(classifiers.extractSemantics('ASICloud', 'x' * 16385), '()')
            call.assert_not_called()

    # Present signals become MeTTa rows; zero strengths are omitted.
    # Example: '{"execution-request":0.8,"danger":0}' -> '((signal execution-request 0.8))'
    def test_semantics(self):
        with patch.object(llm, 'callProvider', return_value='{"execution-request":0.8,"danger":0}'):
            self.assertEqual(classifiers.extractSemantics('ASICloud', 'read file'), '((signal execution-request 0.8))')

    # Unknown signals, bad strengths and MeTTa text are rejected. Example: '{"danger":true}' -> '()'
    def test_semantics_rejects_untrusted_atoms(self):
        for response in ('{"verified-success":1}', '{"danger":true}', '{"danger":-1}', '((signal danger 1))',
                         '{"danger":1,"danger":0}', '[]', '{"execution-request) (eval x":1}'):
            with self.subTest(response=response), patch.object(llm, 'callProvider', return_value=response):
                self.assertEqual(classifiers.extractSemantics('ASICloud', 'message'), '()')

    # A provider failure propagates rather than becoming an empty result.
    # Example: callProvider raises RuntimeError -> extractSemantics raises RuntimeError
    def test_provider_failure_visible(self):
        with patch.object(llm, 'callProvider', side_effect=RuntimeError('unavailable')):
            with self.assertRaises(RuntimeError):
                classifiers.extractSemantics('ASICloud', 'message')

    # A host that provides its own classifiers is used instead, without a provider call.
    # Example: PROVIDES_CLASSIFIERS with extractSemantics -> its result
    def test_host_classifiers_take_precedence(self):
        with patch.object(llm, 'PROVIDES_CLASSIFIERS', True, create=True), \
                patch.object(llm, 'extractSemantics', return_value='((signal danger 0.5))', create=True), \
                patch.object(llm, 'executionConfirmationScore', return_value=0.7, create=True), \
                patch.object(llm, 'callProvider') as call:
            self.assertEqual(classifiers.extractSemantics('Offline', 'message'), '((signal danger 0.5))')
            self.assertEqual(classifiers.executionConfirmationScore('Offline', 'go', 'task'), 0.7)
            call.assert_not_called()

    # Direct text, quoted query text and one query row all parse; two rows are ambiguous.
    # Example: PAYLOAD -> '((goal progress 0.4) ...)'
    def test_snapshot_direct_and_query(self):
        expected = ('((goal progress 0.4) (anti-goal harm 0.8) (modulator urgency 0.2) '
                    '(self-metric resource_usage 0.3))')
        parse = persistence_helpers.parseMotivosState
        self.assertEqual(parse(PAYLOAD), expected)
        self.assertEqual(parse('(("time" ' + json.dumps(PAYLOAD) + '))'), expected)
        self.assertEqual(parse([['time', PAYLOAD]]), expected)
        self.assertEqual(parse([['time', PAYLOAD], ['time', PAYLOAD]]), '()')
        self.assertEqual(parse([['time', PAYLOAD + ' ' * 65536]]), '()')

    # Ambiguous, out-of-range, duplicate or executable content gives '()'. Example: 'unrelated' -> '()'
    def test_snapshot_rejects_ambiguity_and_invalid_data(self):
        for raw in ('', 'unrelated', PAYLOAD + ' junk', json.dumps([PAYLOAD, PAYLOAD]),
                    PAYLOAD.replace('0.4', 'NaN'), PAYLOAD.replace('0.4', '1.1'),
                    PAYLOAD.replace('(goal progress 0.4)', '(goal progress 0.4) (goal progress 0.5)'),
                    PAYLOAD.replace('(goal progress 0.4)', '(eval dangerous)'), PAYLOAD.replace(' AG:', ' WRONG:')):
            with self.subTest(raw=raw):
                self.assertEqual(persistence_helpers.parseMotivosState(raw), '()')


if __name__ == '__main__':
    unittest.main()
