"""Probability scores from correlated retained outcomes; no counterfactual executions."""
import math
import json

from reasoner_benchmark_policy import fields

ROUTES = {
    'ExpectedOperationResult': ('compareReasonerOperationResult', 'exact-operation-result-1'),
    'ExpectedCandidateOutcome': ('compareReasonerCandidateOutcome', 'candidate-outcome-1'),
}


# Example: a legacy candidate name without an explicit probability is not a forecast.
def candidate_probability(prediction):
    if not isinstance(prediction, list) or len(prediction) != 3 or prediction[0] != 'ExpectedCandidateOutcome':
        return None
    probability = prediction[2]
    return probability if type(probability) in (int, float) and math.isfinite(probability) and 0 <= probability <= 1 else None


# Example: absent routing uses only a fixed trusted default; custom functions are never executed.
def trusted_comparator(envelope, routes):
    invocation = fields(fields(envelope)['invocation'])
    prediction = fields(envelope)['proposal'][10]
    schema = prediction[0] if isinstance(prediction, list) and prediction else None
    matches = [fields(route) for route in routes if fields(route)['adapter'] == invocation['adapter']
               and fields(route)['configuration-version'] == invocation['configuration-version']
               and fields(route)['schema'] == schema]
    return not matches or (len(matches) == 1 and schema in ROUTES
                           and (matches[0]['function'], matches[0]['version']) == ROUTES[schema])


# Example: shadow advice can match observed execution without claiming primary attribution.
def candidate_receipt(envelope, evidence):
    invocation = fields(fields(envelope)['invocation'])
    context = ['OperationContext', invocation['session'], invocation['cycle'], invocation['frame']]
    operations = [admission[3] for batch in evidence.get('admissions', [])
                  if batch[1:3] == [context, invocation['invocation-id']] for admission in batch[3]
                  if admission[1] == envelope and admission[3]]
    matches = [receipt for receipt in evidence.get('receipts', [])
               if receipt[2][1:3] == [context, invocation['invocation-id']]
               and any(operation_matches(operation, receipt[2][3]) for operation in operations)]
    unique = {json.dumps(row[1]): row for row in matches}
    if any(unique[json.dumps(row[1])] != row for row in matches):
        return None
    return next(iter(unique.values())) if len(unique) == 1 else None


# Example: matching a candidate name alone cannot rescue a different command or ticket.
def operation_matches(operation, decision):
    return (operation[1:3] == decision[2:4] and operation[6] == decision[4])


# Example: only definite dispatch denial or an executed success/failure supplies a binary label.
def binary_outcome(receipt):
    if not receipt or receipt[3][1] != receipt[2][3]:
        return None
    outcome = receipt[3]
    if outcome[4][1] == 'Blocked':
        return 0
    if outcome[4][1:3] == ['Executed', 'Feasible'] and outcome[3] in ('Success', 'Failure'):
        return int(outcome[3] == 'Success')
    return None


# Example: p=1 with observed failure has Brier 1 and log loss -log(1e-12).
def probability_scores(probability, outcome):
    likelihood = probability if outcome else 1 - probability
    return dict(probability=probability, outcome=outcome, brier_score=(probability - outcome) ** 2,
                log_loss=-math.log(max(1e-12, likelihood)), squared_error=(probability - outcome) ** 2)


# Example: a named operation is graded only against its own retained actual callback.
def grade_candidate(envelope, receipt):
    prediction = fields(envelope)['proposal'][10]
    probability = candidate_probability(prediction)
    if probability is None:
        return dict(status='ungraded', reason='MissingOutcomeProbability')
    if not receipt:
        return dict(status='ungraded', reason='NoObservedAlternative', probability=probability)
    decision = receipt[2][3]
    if prediction[1] not in (decision[2], decision[3]):
        return dict(status='ungraded', reason='MismatchedPredictedOperation', probability=probability)
    outcome = binary_outcome(receipt)
    if outcome is None:
        return dict(status='ungraded', reason='UncertainExecution', probability=probability)
    scores = probability_scores(probability, outcome)
    return dict(scores, status='confirmed' if outcome else 'refuted', grade=1 - scores['brier_score'],
                reason='candidate-outcome-1', outcome_ref=receipt[1], candidate=decision[2])


# Example: only the highest-probability proposal per invocation receives the top-operation hit.
def mark_top_hits(scores):
    grouped = {}
    for row in scores:
        if 'probability' in row:
            row.update(top_ranked=False, hit=None)
            grouped.setdefault(row['invocation'], []).append(row)
    for rows in grouped.values():
        best = max(rows, key=lambda row: row['probability'])
        best['top_ranked'] = True
        best['hit'] = best.get('outcome')


# Example: ten fixed bins measure calibration only on observed binary labels.
def calibration(rows):
    bins = []
    observed = [row for row in rows if 'probability' in row and 'outcome' in row]
    for index in range(10):
        values = [row for row in observed if min(9, int(row['probability'] * 10)) == index]
        if values:
            bins.append(dict(bin=index, count=len(values), probability=sum(row['probability'] for row in values) / len(values),
                             frequency=sum(row['outcome'] for row in values) / len(values)))
    error = sum(row['count'] * abs(row['probability'] - row['frequency']) for row in bins)
    return dict(bins=bins, count=len(observed), error=error / len(observed) if observed else None)
