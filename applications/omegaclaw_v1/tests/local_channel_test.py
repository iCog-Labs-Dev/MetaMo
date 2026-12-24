"""Local channel contracts: bounded JSON inbox and observable stdout acceptance."""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch, Mock

SOURCE = Path(__file__).resolve().parents[1] / 'host/local_channel.py'


# Loads a fresh copy of the local channel under its own name.
# Example: load('local_channel_test').getLastMessage() -> ''
def load(name):
    spec = importlib.util.spec_from_file_location(name, SOURCE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class LocalChannelTest(unittest.TestCase):
    # Bounded inbox in order, oversized inbox rejected, one JSON line out.
    # Example: inbox ['first', 'second'] -> 'first', 'second', ''
    def test_local_channel_bounded_input_and_output(self):
        channel = load('local_channel_test')
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'inbox.json'
            path.write_text(json.dumps(['first', 'second']))
            with patch.dict(os.environ, {'OMEGACLAW_LOCAL_INPUT': str(path)}):
                self.assertEqual(channel.start_local(), 1)
                self.assertEqual([channel.getLastMessage() for _ in range(3)], ['first', 'second', ''])
                path.write_text(json.dumps(['x'] * 33))
                with self.assertRaises(ValueError):
                    channel.start_local()
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                self.assertEqual(channel.send_message('local only'),
                                 '(SendObservation "local:stdout" Accepted)')
            self.assertEqual(json.loads(output.getvalue()), {'channel': 'local', 'message': 'local only'})

    # A failed write or flush propagates instead of reporting acceptance.
    # Example: stdout.flush raises OSError -> send_message raises OSError
    def test_local_acceptance_requires_write_and_flush(self):
        channel = load('local_failure_test')
        for failure in ('write', 'flush'):
            output = Mock()
            getattr(output, failure).side_effect = OSError('stdout unavailable')
            with self.subTest(failure=failure), contextlib.redirect_stdout(output):
                with self.assertRaises(OSError):
                    channel.send_message('may have partially written')
            output.write.assert_called()
            if failure == 'flush':
                output.flush.assert_called_once()


if __name__ == '__main__':
    unittest.main()
