"""Sandboxed writes: path resolution, symlink refusal and size limits."""
import os
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'host'))
import host_files as files
from host_records import ConfigError


class HostFilesTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = os.path.realpath(os.path.join(temporary.name, 'root'))
        self.outside = os.path.realpath(os.path.join(temporary.name, 'outside'))
        os.mkdir(self.root)
        os.mkdir(self.outside)

    def path(self, name):
        return os.path.join(self.root, name)

    def test_root_must_be_canonical_directory(self):
        self.assertEqual(files.writable_root(self.root), self.root)
        link = os.path.join(self.outside, 'link')
        os.symlink(self.root, link)
        for value in (link, 'relative', self.root + '/', os.path.join(self.root, 'missing')):
            with self.assertRaises(ConfigError):
                files.writable_root(value)

    def test_relative_references_resolve_inside_root(self):
        self.assertEqual(files.resolve_write_path(self.root, 'a.txt'), self.path('a.txt'))
        self.assertEqual(files.resolve_write_path(self.root, 'sub/../b.txt'), self.path('b.txt'))
        self.assertEqual(files.resolve_write_path(self.root, self.path('c.txt')), self.path('c.txt'))
        self.assertEqual(files.resolve_write_reference(self.root, 'a.txt'),
                         '"' + self.path('a.txt') + '"')

    def test_escaping_references_are_rejected(self):
        for reference in ('../x.txt', '/etc/passwd', '.', 'sub/../../x', ' a.txt', '',
                          self.root + 'x/a.txt'):
            with self.assertRaises(ConfigError):
                files.resolve_write_path(self.root, reference)
            self.assertEqual(files.resolve_write_reference(self.root, reference), '""')

    def test_overwrite_and_append(self):
        target = self.path('a.txt')
        self.assertEqual(files.write_file(self.root, target, 'hello\n', False),
                         ['ok', f'write-file: wrote 6 bytes to {target}'])
        self.assertEqual(files.write_file(self.root, target, 'more\n', True),
                         ['ok', f'append-file: appended 5 bytes to {target}'])
        self.assertEqual(Path(target).read_text(), 'hello\nmore\n')
        files.write_file(self.root, target, 'new', False)
        self.assertEqual(Path(target).read_text(), 'new')

    def test_nested_directory_must_exist(self):
        self.assertEqual(files.write_file(self.root, self.path('sub/a.txt'), 'x', False),
                         ['error', 'DirectoryUnavailable'])
        os.mkdir(self.path('sub'))
        self.assertEqual(files.write_file(self.root, self.path('sub/a.txt'), 'x', False)[0], 'ok')

    def test_outside_paths_are_refused_at_write_time(self):
        target = os.path.join(self.outside, 'a.txt')
        self.assertEqual(files.write_file(self.root, target, 'x', False),
                         ['error', 'OutsideWritableRoot'])
        self.assertEqual(files.write_file(self.root, self.path('../outside/a.txt'), 'x', False),
                         ['error', 'OutsideWritableRoot'])
        self.assertFalse(os.path.exists(target))

    def test_symlinks_are_refused(self):
        secret = os.path.join(self.outside, 'secret.txt')
        Path(secret).write_text('keep')
        os.symlink(secret, self.path('link.txt'))
        self.assertEqual(files.write_file(self.root, self.path('link.txt'), 'x', False),
                         ['error', 'SymlinkRejected'])
        os.symlink(self.outside, self.path('dir'))
        self.assertEqual(files.write_file(self.root, self.path('dir/secret.txt'), 'x', False),
                         ['error', 'DirectoryUnavailable'])
        self.assertEqual(Path(secret).read_text(), 'keep')

    def test_non_regular_targets_are_refused(self):
        os.mkdir(self.path('folder'))
        self.assertEqual(files.write_file(self.root, self.path('folder'), 'x', False),
                         ['error', 'NotRegularFile'])
        os.mkfifo(self.path('pipe'))
        self.assertEqual(files.write_file(self.root, self.path('pipe'), 'x', False),
                         ['error', 'NotRegularFile'])

    def test_size_limits(self):
        large = 'x' * (files.MAX_WRITE_BYTES + 1)
        self.assertEqual(files.write_file(self.root, self.path('a.txt'), large, False),
                         ['error', 'ContentTooLarge'])
        self.assertEqual(files.write_file(self.root, self.path('a.txt'), 'a\x00b', False),
                         ['error', 'ContentTooLarge'])
        chunk = 'y' * files.MAX_WRITE_BYTES
        target = self.path('log.txt')
        for _ in range(files.MAX_FILE_BYTES // files.MAX_WRITE_BYTES):
            self.assertEqual(files.write_file(self.root, target, chunk, True)[0], 'ok')
        self.assertEqual(files.write_file(self.root, target, 'z', True), ['error', 'FileTooLarge'])
        self.assertEqual(os.path.getsize(target), files.MAX_FILE_BYTES)

    def test_root_changed_after_configuration(self):
        target = self.path('a.txt')
        os.rmdir(self.root)
        self.assertEqual(files.write_file(self.root, target, 'x', False),
                         ['error', 'OutsideWritableRoot'])


if __name__ == '__main__':
    unittest.main()
