"""Temporary trusted config for real host provisioning/dispatch tests."""
import copy
import json
from pathlib import Path
import tempfile

_temp = None
_config = None
_path = None


# Example: general lifecycle regressions have headroom; budget tests opt into 10/2.
def setup(profile="regression"):
    global _temp, _config, _path
    _temp = tempfile.TemporaryDirectory(prefix="omegaclaw-host-config-")
    root = Path(_temp.name).resolve()
    data = root / 'input "quoted".txt'
    data.write_text("observed local file content", encoding="utf-8")
    _config = json.loads((Path(__file__).resolve().parents[2] / "host" / "host_dispatch.example.json").read_text())
    _config["frame_id"] = "configured-frame"
    _config["allowed_files"] = [str(data)]
    _config["commands"][0]["arguments"] = [str(data)]
    for name in ("global", "frame"):
        _config[name]["permissions"] = ["files.read", "files.read:" + str(data), "frames.read"]
        if profile != "bounded":
            _config[name]["budgets"][0]["available"] = 1000
    _path = root / "host.json"
    return write("allowed")


def write(variant):
    config = copy.deepcopy(_config)
    if variant == "permission-denied":
        config["frame"]["permissions"] = ["frames.read"]
    elif variant == "frame-denied":
        config["frame"]["permissions"] = ["files.read"]
    elif variant == "ambiguous":
        other = _path.parent / "other.txt"
        other.write_text("other content", encoding="utf-8")
        config["allowed_files"].append(str(other))
        config["commands"].append({"skill": "read-file", "arguments": [str(other)]})
        for scope in ("global", "frame"):
            config[scope]["permissions"].append("files.read:" + str(other))
    elif variant == "global-denied":
        config["global"]["skills"] = []
    elif variant == "budget-denied":
        config["frame"]["budgets"][0]["available"] = 0
    elif variant == "constraint-denied":
        config["frame"]["constraints"].append(["DenySkill", "read-file"])
    elif variant == "cost-denied":
        config["global"]["constraints"] = [["MaxCost", "commands", "units", 0]]
    elif variant == "empty":
        config["commands"] = []
    elif variant == "verify":
        config["commands"].append({"skill": "verify-relation", "arguments": []})
        for scope in ("global", "frame"):
            config[scope]["skills"].append("verify-relation")
            config[scope]["permissions"].append("frames.verify")
    elif variant == "invalid":
        config["frame"]["constraints"].append(["UnimplementedConstraint", "x"])
    elif variant != "allowed":
        raise ValueError("unknown fixture variant")
    _path.write_text(json.dumps(config), encoding="utf-8")
    return str(_path)


def command():
    return '(read-file ' + json.dumps(_config["allowed_files"][0]) + ')'


# Example: idle policy owns a session account and never installs a task frame;
# "sweeps-larger" grants the declared sweeps with a 10-command session budget.
def write_idle(variant="allowed"):
    config = copy.deepcopy(_config)
    config['frame_id'] = 'current-frame'
    config['global']['skills'].append('host-maintenance')
    config['global']['permissions'].append('maintenance.memory-rent')
    idle = copy.deepcopy(config['frame'])
    idle['skills'] = ['host-maintenance']
    idle['permissions'] = ['maintenance.memory-rent']
    idle['constraints'] = []
    idle['budgets'][0]['available'] = 2
    if variant == 'permission-denied':
        idle['permissions'] = []
    elif variant == 'budget-denied':
        idle['budgets'][0]['available'] = 0
    elif variant == 'larger-ceiling':
        idle['budgets'][0]['available'] = 10
    elif variant in ('sweeps', 'sweeps-larger'):
        operations = ['memory-rent', 'recharge-accounting', 'episode-replay']
        idle['budgets'][0]['available'] = 10 if variant == 'sweeps-larger' else 2
        config['global']['permissions'] += ['maintenance.recharge-accounting', 'maintenance.episode-replay']
        idle['permissions'] = ['maintenance.' + operation for operation in operations]
        config['idle_maintenance'] = dict(session=idle, commands=[
            dict(skill='host-maintenance', arguments=[operation]) for operation in operations])
        _path.write_text(json.dumps(config), encoding='utf-8')
        return str(_path)
    elif variant == 'removed':
        _path.write_text(json.dumps(config), encoding='utf-8')
        return str(_path)
    elif variant != 'allowed':
        raise ValueError('unknown idle policy variant')
    config['idle_maintenance'] = dict(session=idle, commands=[dict(skill='host-maintenance', arguments=['memory-rent'])])
    _path.write_text(json.dumps(config), encoding='utf-8')
    return str(_path)


def write_send(variant):
    config = copy.deepcopy(_config)
    config['destination'] = {'channel': 'local', 'recipient': 'stdout'}
    config['commands'].append({'skill': 'send', 'arguments': ['observed reply']})
    for name in ('global', 'frame'):
        config[name]['skills'].append('send')
        config[name]['permissions'].extend(['channels.send', 'channels.send:local:stdout'])
        config[name]['egress'] = ['local:stdout']
    if variant == 'permission-denied':
        config['frame']['permissions'].remove('channels.send:local:stdout')
    elif variant == 'egress-denied':
        config['global']['egress'] = []
    elif variant == 'budget-denied':
        config['frame']['budgets'][0]['available'] = 0
    elif variant == 'cost-denied':
        config['global']['constraints'] = [['MaxCost', 'commands', 'units', 0]]
    elif variant == 'skill-denied':
        config['global']['skills'].remove('send')
    elif variant != 'allowed':
        raise ValueError('unknown send variant')
    _path.write_text(json.dumps(config), encoding='utf-8')
    return str(_path)


def write_clarification(variant):
    write_send(variant)
    config = json.loads(_path.read_text(encoding='utf-8'))
    config['commands'].append({'skill': 'send', 'arguments': ['Which file?'],
                               'candidate': 'ask-clarification'})
    _path.write_text(json.dumps(config), encoding='utf-8')
    return str(_path)


def write_irc(variant):
    write_clarification('allowed')
    config = json.loads(_path.read_text(encoding='utf-8'))
    config['destination'] = dict(channel='irc', recipient='#room',
                                 server='IRC.Example.org', port=6667)
    destination = 'irc:irc.example.org:6667:#room'
    for name in ('global', 'frame'):
        config[name]['permissions'].remove('channels.send:local:stdout')
        config[name]['permissions'].append('channels.send:' + destination)
        config[name]['egress'] = [destination]
    if variant != 'allowed':
        name, denied = variant.split('-')
        if name not in ('global', 'frame') or denied not in ('permission', 'egress'):
            raise ValueError('unknown IRC variant')
        if denied == 'permission':
            config[name]['permissions'].remove('channels.send:' + destination)
        else:
            config[name]['egress'] = ['irc:other.example.org:6667:#room']
    _path.write_text(json.dumps(config), encoding='utf-8')
    return str(_path)


_send_output = None
_send_capture = None


def capture_local_output():
    import contextlib
    import io
    global _send_output, _send_capture
    _send_output = io.StringIO()
    _send_capture = contextlib.redirect_stdout(_send_output)
    _send_capture.__enter__()
    return 1


def local_send_count(message='observed reply'):
    rows = [json.loads(line) for line in _send_output.getvalue().splitlines()]
    return sum(row == {'channel': 'local', 'message': message} for row in rows)


def finish_local_capture():
    _send_capture.__exit__(None, None, None)
    return 1


def fail_local_flush():
    # Keep actual writes observable; only flush fails after output was written.
    def failed_flush():
        raise OSError('fixture stdout flush failure')
    _send_output.flush = failed_flush
    return 1


def restore_local_flush():
    del _send_output.flush
    return 1


def revoke_frame_command():
    import janus
    return int(janus.query_once("mm_dispatch_revoke(['show-current-frame'])")["truth"])


def set_frame_status(status):
    import janus
    if status not in ("Blocked", "Active"):
        raise ValueError("unsupported fixture status")
    return int(janus.query_once(
        "sread(Source, _Command), oc_dispatch_mutate(eval(_Command, _))",
        {"Source": "(change-state! &cfv2-current-status " + status + ")"},
    )["truth"])


def replace_file_content():
    Path(_config["allowed_files"][0]).write_text("changed after invocation", encoding="utf-8")
    return 1


def install_failure_handler():
    import janus
    source = str(Path(__file__).with_name('dispatch.pl'))
    return int(janus.query_once('ensure_loaded(Source), hostFailureFixtureInstall',
                               {'Source': source})['truth'])


def remove_file():
    Path(_config["allowed_files"][0]).unlink()
    return 1


def empty_file():
    Path(_config["allowed_files"][0]).write_text("")
    return 1


def rejects_invalid():
    import host_dispatch_config
    import host_provisioning as provisioning
    try:
        provisioning.provision(write("invalid"))
    except host_dispatch_config.ConfigError:
        return 1
    return 0


def cleanup():
    _temp.cleanup()
    return 1
