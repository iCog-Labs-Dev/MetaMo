# Answer validation protocol

Defined before running the policies. No controller weights, truth formulas, or
selection bonuses will be tuned on these cases during this experiment.

## Expected outcomes

Labels are predeclared simulated-world outcomes. They are withheld from the
reasoner and used only to classify the returned answer. These are hand-authored
stress cases, not independently collected data or calibrated observations.

| Family | Positive world | Negative world | Observations supplied to PLN |
|:---|:---|:---|:---|
| Chain | Access was granted | Access was denied | Three implication links; last link favors the world's direction |
| Distracted | Access was granted | Access was denied | Same chain plus two unrelated high-confidence fact-rule pairs |
| Conflict | Access was granted | Access was denied | Correct but lower-confidence record competes with an overconfident corrupted record |
| Revision | Access was granted | Access was denied | Two agreeing observations with disjoint evidence IDs; each confidence is 0.6 |
| Weak | Access was granted | Access was denied | One fact-rule path with confidence too low for the acceptance thresholds |

Conflict records intentionally contain misinformation. Their labels do not imply
the reasoner has enough information to identify which source is trustworthy.
Incorrect answers here measure vulnerability to misleading inputs, not proof
that a PLN truth formula is wrong. Term names such as CorruptV carry no special
meaning for the controller. The paired positive/negative variants and the
chain/distracted variants are related cases, not independent samples.

## Fixed comparison

- Ten cases, original and reversed premise order.
- Application budgets: 1, 3, 5. Minimum confidence: 0.7, 0.85.
- Six policies: default dynamic/fixed-state, threshold-aware dynamic/fixed-state,
  confidence-first, and query-relevance.
- Identical beliefs, query, default controller state, priors, and evidence IDs
  for each corresponding setting.
- Priors for every symbolic term in these fixtures are strength 0.5,
  confidence 0.95, defined in each entrypoint for PeTTa's scope rules.
- 120 settings per policy; 720 policy runs. No wall-clock performance claims.

## Metrics

A correct answer must be accepted at the requested confidence and agree with the
world's direction: strength >= 0.5 is positive; strength < 0.5 is negative.
An incorrect acceptance meets the confidence threshold but has the wrong
direction. Unaccepted conclusions count as unanswered. Evaluation errors are
reported separately. Report correct/settings, incorrect/settings, unanswered,
and precision among accepted answers; zero accepted answers give unavailable
precision.

Record applications until acceptance or termination, estimated rule cost, rules
applied, and replayed fresh-proposal occurrences. Unanswered-run work must not be
described as applications needed to answer. Compare premise orders within the
same case, policy, budget, and threshold. Direction agreement measures binary
answer quality, not calibration of the numerical strength estimate.


