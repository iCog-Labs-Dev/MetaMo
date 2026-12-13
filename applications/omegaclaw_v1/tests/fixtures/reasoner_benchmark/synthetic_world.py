"""Seeded simulated actions. Private rules are exposed only to the evaluator."""
import hashlib
import json
import os
from pathlib import Path
import random

OPERATIONS = dict(zip(('read', 'search', 'shell', 'send'),
                      ('retrieve-memory', 'search-knowledge', 'learn', 'background-work')))
_state = {}


# Example: randomness depends on semantic cycle/action keys, not invocation order or adapter ID.
def draw(*parts):
    encoded = json.dumps([_state['seed'], *parts], sort_keys=True).encode()
    return random.Random(int.from_bytes(hashlib.sha256(encoded).digest(), 'big'))


# Example: resetting a comparison discards all private rules, counters and pending features.
def reset(config, seed):
    _state.clear()
    _state.update(config=config, seed=seed, cycle=0, calls={kind: 0 for kind in OPERATIONS})
    _state['rules'] = {kind: draw('rule', kind).randint(0, 1) for kind in OPERATIONS}
    output = Path(os.environ['OMEGACLAW_BENCHMARK_OUTPUT'])
    (output / 'oracle-world.json').write_text(json.dumps(dict(config=config, seed=seed, rules=_state['rules']), indent=2))


# Example: query length and path class are visible, while their failure rules remain hidden.
def features(kind):
    rng = draw('features', _state['cycle'], kind)
    values = [rng.randint(0, 1), rng.randint(0, 1)]
    if kind == 'shell':
        values[0] = int(_state['calls'][kind] >= 3)
    return values


# Example: actions share the same exogenous features before decisions diverge.
def begin_cycle(cycle):
    _state['cycle'] = cycle
    _state['public'] = {kind: features(kind) for kind in OPERATIONS}
    return 1


# Example: these public facts contain neither oracle labels nor secret rule bits.
def public():
    config = _state['config']
    return dict(cycle=_state['cycle'], operations=[dict(id=kind, candidate=candidate, features=_state['public'][kind])
                for kind, candidate in OPERATIONS.items()],
                distractors=[dict(id=index, value=draw('distractor', _state['cycle'], index).randint(0, 100))
                             for index in range(config['distractors'])])


# Example: depth two needs both conditions; drift reverses the rule at the declared cycle.
def probability(kind):
    config = _state['config']
    rule = _state['rules'][kind]
    if config['drift_cycle'] and _state['cycle'] >= config['drift_cycle']:
        rule = 1 - rule
    values = _state['public'][kind]
    blocked = values[0] == rule and (config['rule_depth'] == 1 or values[1] == rule)
    return config['noise_rate'] if blocked else 1 - config['noise_rate']


# Example: oracle probabilities are saved before execution but never admitted to the adapter.
def snapshot():
    return dict(public=public(), probabilities={kind: probability(kind) for kind in OPERATIONS},
                outcomes={kind: int(draw('outcome', _state['cycle'], kind).random() < probability(kind)) for kind in OPERATIONS},
                drift_cycle=_state['config']['drift_cycle'], calls=dict(_state['calls']))


# Example: a simulated shell never launches a subprocess and a simulated send has no channel.
def execute(path):
    kind = Path(path).stem
    if kind not in OPERATIONS:
        raise ValueError('unknown synthetic operation')
    chance = probability(kind)
    success = draw('outcome', _state['cycle'], kind).random() < chance
    _state['calls'][kind] += 1
    return ['SyntheticExecution', int(success), json.dumps(dict(operation=kind, cycle=_state['cycle'], success=success))]


# Example: all four simulated operations retain real read-file policy and unit-cost dispatch contracts.
def provision(frame, initial):
    import host_dispatch_config as host
    import host_config_fixture
    import host_mode_fixture
    import janus
    if initial['policy'] not in ('allowed', 'permission-denied', 'budget-denied'):
        raise ValueError('unsupported synthetic policy')
    config = host_mode_fixture._config.copy()
    paths = [Path(host_config_fixture._path).parent / (kind + '.txt') for kind in OPERATIONS]
    for path in paths:
        path.write_text('synthetic operation; dispatched only by the simulated executor')
    rows = [host.binding(dict(skill='read-file', arguments=[str(path)]), host.Symbol(frame), [str(path)]) for path in paths]
    for row, candidate in zip(rows, OPERATIONS.values()):
        row[2][-1] = host.Symbol(candidate)
        row[3][1] = host.record('candidate', host.Symbol(candidate))
    source = host.encode(host.record('HostDispatchConfig', scope(config['global'], 'Global', paths, initial),
                                    scope(config['frame'], host.record('FrameTarget', host.Symbol(frame)), paths, initial), rows))
    return int(janus.query_once('hostInstallConfig(Source, CompletionSource)', {'Source': source, 'CompletionSource': host.completion_policy(config)})['truth'])


# Example: changing task bindings never replenishes an already consumed native account.
def scope(value, target, paths, initial):
    import copy
    import host_dispatch_config as host
    value = copy.deepcopy(value)
    value['skills'] = ['read-file']
    value['permissions'] = ['frames.read', 'files.read', *['files.read:' + str(path) for path in paths]]
    key = 'global' if target == 'Global' else 'frame'
    value['budgets'][0]['available'] = initial['budgets'][key]
    if key == 'frame' and initial['policy'] == 'permission-denied':
        value['permissions'] = []
    if key == 'frame' and initial['policy'] == 'budget-denied':
        value['budgets'][0]['available'] = 0
    return host.scope(value, host.Symbol(target) if isinstance(target, str) else target)
