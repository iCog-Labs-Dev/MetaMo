"""Real host configuration with a writable root, for write-plan dispatch tests."""
import json
import os
from pathlib import Path

import host_config_fixture as files
import host_dispatch_config as host

_path = None
_root = None


# Example: setup() returns a config path granting reads of the fixture file and
# writes plus appends under a fresh sandbox directory.
def setup():
    global _path, _root
    _path = Path(files.setup())
    _root = str(_path.parent / 'sandbox')
    os.mkdir(_root)
    return write('allowed')


# Example: write('write-denied') keeps the binding but drops the frame's root grant.
def write(variant):
    config = json.loads(Path(files.write('allowed')).read_text(encoding='utf-8'))
    config['writable_root'] = _root
    config['commands'] += [{'skill': 'write-file', 'arguments': [_root]},
                           {'skill': 'append-file', 'arguments': [_root]}]
    for scope in ('global', 'frame'):
        config[scope]['skills'] += ['write-file', 'append-file']
        config[scope]['permissions'] += ['files.write', 'files.write:' + _root,
                                         'files.append', 'files.append:' + _root]
        config[scope]['constraints'] = [row for row in config[scope]['constraints']
                                        if row != ['DenySkill', 'write-file']]
    if variant == 'write-denied':
        config['frame']['permissions'].remove('files.write:' + _root)
    elif variant != 'allowed':
        raise ValueError('unknown write fixture variant')
    _path.write_text(json.dumps(config), encoding='utf-8')
    return str(_path)


def root():
    return host.encode(_root)


# Example: path('notes.txt') -> "\"<sandbox>/notes.txt\"" as a MeTTa string.
def path(name):
    return host.encode(os.path.join(_root, name))


def read(name):
    target = Path(_root) / name
    return target.read_text(encoding='utf-8') if target.exists() else ''


# Example: 1 when (write-file "<sandbox>") is installed in the host catalog.
def root_binding_installed():
    import janus
    bound = janus.query_once("mm_dispatch_binding(['write-file',Root],_,_)")
    return int(bound.get('truth', False) and bound['Root'] == _root)
