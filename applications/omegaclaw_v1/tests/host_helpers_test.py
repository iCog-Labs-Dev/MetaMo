"""Offline contracts for MetaMo's host helpers: status questions, explicit progress,
observation merging and runtime context."""
import importlib.util
import json
import os
from pathlib import Path
import unittest

source = Path(__file__).resolve().parents[1] / 'host/host_helpers.py'
spec = importlib.util.spec_from_file_location('host_helpers', source)
helpers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helpers)


class HostHelpersTest(unittest.TestCase):
    # Narrow status-only questions are recognized. Example: 'Is it done?' -> 1
    def test_status_questions(self):
        for text in ('What happened?', 'Is it done?', 'Any updates?', 'What is the status of my task?', '  DID IT WORK?  '):
            with self.subTest(text=text):
                self.assertEqual(helpers.is_result_status_question(text), 1)

    # Mixed requests, prose and non-strings are not. Example: 'Read the status file' -> 0
    def test_not_status_only(self):
        for text in (None, [], '', 'Read the status file', 'Is it done? Then delete the file', 'done', 'x' * 1201):
            with self.subTest(text=text):
                self.assertEqual(helpers.is_result_status_question(text), 0)

    # Example: self.progress(['one']) -> '{"task_id": "task", "completed_steps": ["one"], "status": "Ready"}'
    def progress(self, completed, status='Ready', task_id='task'):
        return json.dumps(dict(task_id=task_id, completed_steps=completed, status=status))

    # Ready work remains while completed steps are a proper prefix. Example: ['one'] of two -> 1
    def test_pending_prefix(self):
        plan = json.dumps(dict(task_id='task', steps=['one', 'two']))
        self.assertEqual(helpers.task_needs_more_execution(plan, self.progress([])), 1)
        self.assertEqual(helpers.task_needs_more_execution(plan, self.progress(['one'])), 1)
        self.assertEqual(helpers.task_needs_more_execution(plan, self.progress(['one', 'two'])), 0)

    # Wrong order, repeats, another task or a non-Ready status hold. Example: ['two'] -> 0
    def test_correlation_and_holds(self):
        plan = json.dumps(dict(task_id='task', steps=['one', 'two']))
        for progress in (self.progress(['two']), self.progress(['one', 'one']), self.progress([], task_id='other'),
                         *(self.progress(['one'], state) for state in ('Blocked', 'Unobserved', 'Failed', 'Unknown'))):
            self.assertEqual(helpers.task_needs_more_execution(plan, progress), 0)

    # Prose, malformed JSON, duplicates and oversized input give 0. Example: 'done' -> 0
    def test_unstructured_and_malformed(self):
        for plan, progress in [('Read two files', 'done'), ('{}', '{}'), ('[]', '[]'), ('null', 'null'),
                               ('{"task_id":"task","steps":["one","one"]}', self.progress([])),
                               ('{"task_id":"task","task_id":"other","steps":["one"]}', self.progress([])),
                               (json.dumps(dict(task_id='task', steps=list(map(str, range(17))))), self.progress([])),
                               ('x' * 1201, ''), (None, '')]:
            self.assertEqual(helpers.task_needs_more_execution(plan, progress), 0)

    # Each result is its own line; an identical trailing line merges once. Example: ('a', 'b') -> 'a\nb'
    def test_merge_observations(self):
        merge = helpers.merge_observed_execution_commands
        self.assertEqual(merge(None, 'a'), 'a')
        self.assertEqual(merge('a', None), 'a')
        self.assertEqual(merge('a', 'b'), 'a\nb')
        self.assertEqual(merge('a\nb', 'b'), 'a\nb')
        self.assertEqual(merge('b\na', 'b'), 'b\na\nb')
        self.assertEqual(merge(b'caf\xc3\xa9', 'x'), 'café\nx')

    # The context reports the current working directory. Example: '{"working_directory":"/w"}'
    def test_runtime_context(self):
        self.assertEqual(json.loads(helpers.runtime_context()), {'working_directory': os.getcwd()})


if __name__ == '__main__':
    unittest.main()
