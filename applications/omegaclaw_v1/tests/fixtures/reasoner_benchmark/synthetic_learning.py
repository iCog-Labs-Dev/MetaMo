"""Shared fixture learner: conditional frequencies from this run's observed outcomes only."""
from collections import defaultdict, deque
import json
import os
from pathlib import Path

_samples = defaultdict(lambda: deque(maxlen=16))
_pending = {}


# Example: a fresh process starts with no learned evidence; reset is also explicit for unit checks.
def reset():
    _samples.clear()
    _pending.clear()


# Example: depth two conditions on both public bits; hidden rule parameters are never an input.
def key(kind, features, depth):
    return kind, tuple(features[:depth])


# Example: a Beta(1,1) prior gives p=0.5 until this context has observed evidence.
def forecast(kind, features, depth):
    samples = _samples[key(kind, features, depth)]
    return (1 + sum(samples)) / (2 + len(samples))


# Example: intake records public features under the exact invocation before the outcome exists.
def prepare(invocation, public, depth):
    _pending[invocation] = (public, depth)
    return [forecast(row['id'], row['features'], depth) for row in public['operations']]


# Example: only the executed operation updates its conditional counts; replay is consumed once.
def observe(invocation, candidate, outcome):
    pending = _pending.pop(invocation, None)
    if pending is None or outcome not in ('Success', 'Failure'):
        return 0
    public, depth = pending
    row = next(row for row in public['operations'] if row['candidate'] == candidate)
    _samples[key(row['id'], row['features'], depth)].append(int(outcome == 'Success'))
    record_update(invocation, row, outcome, depth)
    return 1


# Example: feedback evidence records only the observed operation, never alternative oracle labels.
def record_update(invocation, row, outcome, depth):
    output = os.environ.get('OMEGACLAW_BENCHMARK_OUTPUT')
    if output is None:
        return
    record = dict(invocation=invocation, operation=row['id'], features=row['features'][:depth],
                  outcome=outcome, model_version='conditional-counts-1',
                  retained_samples=len(_samples[key(row['id'], row['features'], depth)]))
    with (Path(output) / 'world-learning.jsonl').open('a') as stream:
        stream.write(json.dumps(record) + '\n')


# Example: explicit host sensor facts and observed-count priors become data, not executable code.
def native_facts(source, frame, public, depth):
    import host_dispatch_config as host
    facts = []
    engine, frame_id = host.Symbol(source), host.Symbol(frame)
    implication = host.Symbol('==>' if source == 'nars' else 'Implication')
    reference = host.record('ObservationRef', 'synthetic-public-v1', str(public['cycle']))
    for row in public['operations']:
        candidate = host.Symbol(row['candidate'])
        condition = host.record('WorldCase', frame_id, candidate, row['features'][:depth])
        predicted = host.record('CandidateSucceeds', frame_id, candidate)
        probability = forecast(row['id'], row['features'], depth)
        rule_reference = host.record('ObservationRef', 'synthetic-model-v1',
                                     str(key(row['id'], row['features'], depth)) + ':' + str(list(_samples[key(row['id'], row['features'], depth)])))
        facts.extend([native(engine, condition, 1, reference),
                      native(engine, [implication, condition, predicted], probability, rule_reference)])
    facts.extend(native(engine, host.record('WorldDistractor', row['id'], row['value']), 1, reference)
                 for row in public['distractors'])
    return encode_facts(facts)


# Example: volatile probabilities are allowed here; policy/resource integer encoding stays unchanged.
def encode_facts(value):
    import host_dispatch_config as host
    if type(value) is float:
        return repr(value)
    if isinstance(value, list):
        return '(' + ' '.join(encode_facts(item) for item in value) + ')'
    return host.encode(value)


# Example: native truth keeps probability and evidence confidence as separate components.
def native(engine, claim, probability, reference):
    import host_dispatch_config as host
    return host.record('ReasonerNativeFact', engine,
                       host.record('Sentence', [claim, host.record('stv', probability, 0.9)], [reference]))
