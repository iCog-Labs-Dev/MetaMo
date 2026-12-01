"""Independent hidden-world evaluation from retained pre-dispatch oracle and real receipts."""
import json
from pathlib import Path


# Example: the simulated service's semantic outcome must agree with independently sampled ground truth.
def verified_outcome(row):
    observation, world = row.get('observation'), row.get('world_before', {})
    if not observation or 'outcomes' not in world or not observation[3]:
        return None
    decision, result, outcome = observation[1:4]
    if outcome[1] != decision or outcome[4] != result:
        return None
    if result[1] == 'Blocked' and outcome[3] == 'Blocked':
        return 0
    if result[1:3] != ['Executed', 'Feasible']:
        return None
    kind = Path(decision[3][1]).stem if decision[3] else None
    payload = result[3][-1] if isinstance(result[3], list) and result[3][:1] == ['Error'] else result[3]
    try:
        value = json.loads(payload)
    except (TypeError, ValueError):
        return None
    expected = world['outcomes'].get(kind)
    valid = value == dict(operation=kind, cycle=row['cycle'], success=bool(expected))
    return expected if valid and outcome[3] == ('Success' if expected else 'Failure') else None


# Example: frame accounts vary after replacements; only the shared global command account is counted.
def global_spent(host):
    return sum(account[3] for account in host[4][1] if account[1][2:5] == ['Global', 'commands', 'units'])


# Example: oracle regret compares only operations admitted in this run under its actual policy/budget.
def sample(row):
    world = row.get('world_before', {})
    observation = row.get('observation')
    if 'probabilities' not in world or not observation or not observation[1][3]:
        return dict(cycle=row['cycle'], status='ungraded', reason='NoObservedWorldDecision')
    kind = Path(observation[1][3][1]).stem
    eligible = [item['id'] for item in world['public']['operations'] if item['candidate'] in row.get('admitted_candidates', [])]
    if kind not in eligible:
        return dict(cycle=row['cycle'], status='ungraded', reason='MissingAdmittedWorldOperation')
    outcome = verified_outcome(row)
    budget = global_spent(observation[4]) - global_spent(row['host_before'])
    return dict(cycle=row['cycle'], status='observed' if outcome is not None else 'ungraded',
                selected=kind, outcome=outcome, budget_used=budget,
                regret=max(world['probabilities'][name] for name in eligible) - world['probabilities'][kind],
                drift_cycle=world['drift_cycle'])


# Example: three consecutive low-regret decisions are an explicit recovery criterion, not proof of learning.
def drift_recovery(rows):
    streak = 0
    for row in rows:
        drift = row.get('drift_cycle', 0)
        if not drift or row['cycle'] < drift:
            continue
        streak = streak + 1 if row.get('regret', 1) <= 0.05 and row['status'] == 'observed' else 0
        if streak == 3:
            return row['cycle'] - drift
    return None


# Example: no execution and zero budget are unavailable efficiency, never fabricated perfect results.
def summarize(rows):
    observed = [row for row in rows if row['status'] == 'observed']
    regrets = [row['regret'] for row in observed]
    spent = sum(row.get('budget_used', 0) for row in rows)
    successes = sum(row['outcome'] for row in observed)
    return dict(total=len(rows), observed=len(observed), missing=len(rows) - len(observed),
                cumulative_regret=sum(regrets) if regrets else None,
                mean_regret=sum(regrets) / len(regrets) if regrets else None,
                successes=successes, budget_used=spent, successes_per_budget=successes / spent if spent else None,
                cycles_to_adapt_after_drift=drift_recovery(rows),
                adaptation_criterion='three consecutive admitted decisions with expected regret <= 0.05',
                denominators=dict(mean_regret=len(regrets), successes_per_budget=spent))
