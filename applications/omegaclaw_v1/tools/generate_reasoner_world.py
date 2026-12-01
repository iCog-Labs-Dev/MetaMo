"""Generate bounded hidden-rule scenarios and a matched native/NARS/PLN matrix."""
import argparse
import copy
import json
import os
from pathlib import Path

from reasoner_benchmark_formats import CARRIED_STATE, validate_scenario
from benchmark_reasoners import _source_versions

APP = Path(__file__).resolve().parents[1]
FIXTURES = APP / 'tests/fixtures/reasoner_benchmark'


# Example: changing noise or drift changes environment difficulty, not the native scoring rule.
def scenario(seed, cycles=32, calibration=12, noise=0.1, depth=1, drift=20, distractors=0, budget=None):
    if not 3 <= calibration < cycles <= 64 or not 0 <= drift <= cycles:
        raise ValueError('need 3 <= calibration < cycles <= 64 and drift within the run (zero disables it)')
    value = json.loads((FIXTURES / 'deterministic.scenario.json').read_text())
    value.update(scenario_id=f'hidden-rules-v1-seed-{seed}', description='Four simulated services; real normal selection/dispatch; evaluator-only oracle.')
    workspace = Path(os.environ.get('PETTA_PATH', APP.parents[2])).resolve()
    value['source_versions'] = {key: revision for key, revision in _source_versions(workspace).items() if revision is not None}
    initial = value['initial_state']
    initial.update(fixture='tests/fixtures/reasoner_benchmark/synthetic_fixture.metta', reset='benchmarkSyntheticSetup',
                   inputs=['Choose one synthetic operation'] + [f'replace: Choose one synthetic operation for step {n}' for n in range(2, cycles + 1)],
                   budgets=dict(global_=cycles if budget is None else budget, frame=cycles))
    initial['budgets']['global'] = initial['budgets'].pop('global_')
    initial.pop('operations', None)
    initial['world'] = dict(version='hidden-rules-v1', noise_rate=noise, rule_depth=depth,
                            drift_cycle=drift, distractors=distractors, calibration_cycles=calibration)
    value['configuration']['seed'] = seed
    value['resource_limits'].update(max_cycles=cycles, max_elapsed_ms=120000)
    value['resource_limits']['intake_limits'] = value['resource_limits']['intake_limits'].replace('max-engine-steps 100', 'max-engine-steps 128').replace('max-payload-nodes 4096', 'max-payload-nodes 16384')
    value['episodes'] = dict(cycles=[calibration, cycles - calibration], carry=list(CARRIED_STATE), roles=['calibration', 'evaluation'])
    value['evaluation']['checks'] = [dict(cycle=n, oracle='synthetic-outcome-v1') for n in range(1, cycles + 1)]
    return validate_scenario(value)


# Example: controls vary independently; advisory activation still requires actual calibration grades.
def variants(base, cap=0.05):
    native = {name: copy.deepcopy(base[name]) for name in ('adapter', 'configuration')}
    rows = [native]
    for source in ('nars', 'pln'):
        for influence, learning in ((False, False), (False, True), (True, False), (True, True)):
            adapter = dict(id='synthetic-' + source, adapter_version='synthetic-1', engine_version='local-libraries',
                           configuration_version='synthetic-1', registration='tests/fixtures/reasoner_benchmark/synthetic_adapter.metta')
            controls = dict(collection=True, influence=influence, assessment=True, learning=learning,
                            influence_cap=cap if influence else 0, seed=base['configuration']['seed'])
            rows.append(dict(adapter=adapter, configuration=controls))
    return rows


# Example: generated artifacts are data-only inputs to the existing benchmark launcher.
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--seed', type=int, nargs='+', default=[37])
    for name, default in (('cycles', 32), ('calibration', 12), ('depth', 1), ('drift', 20), ('distractors', 0)):
        parser.add_argument('--' + name, type=int, default=default)
    parser.add_argument('--noise', type=float, default=0.1)
    parser.add_argument('--budget', type=int)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    for seed in args.seed:
        value = scenario(seed, args.cycles, args.calibration, args.noise, args.depth, args.drift, args.distractors, args.budget)
        (args.output / f'world-{seed}.scenario.json').write_text(json.dumps(value, indent=2) + '\n')
        (args.output / f'world-{seed}.matrix.json').write_text(json.dumps(variants(value), indent=2) + '\n')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
