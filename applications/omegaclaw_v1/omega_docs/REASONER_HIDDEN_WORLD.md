# Probability grading and hidden-world comparisons

A candidate prediction has the form `(ExpectedCandidateOutcome retrieve-memory 0.8)`. The probability describes dispatch success, separately from engine evidence confidence. Built-in collection queries `CandidateSucceeds` separately from `Recommend`: a recommendation alone cannot supply a success probability. Older predictions without a probability remain ungraded.

The trusted `candidate-outcome-1` route in `reasoners/host_reasoner_comparators.metta` matches the retained invocation, candidate, concrete command and original ticket to an immutable callback receipt. Definite success is 1; executed failure or dispatch denial is 0. Uncertainty, missing callbacks and unexecuted alternatives have no binary label. Shadow agreement grants no selection attribution. Rejected advice may be evaluated if its exact captured operation was independently executed; it gains no execution authority.

For each observed forecast, exported predictions contain Brier score `(p-y)^2`, natural-log loss `-ln(max(1e-12, p(y)))`, and grade `1-Brier`. A successful event is marked Confirmed and an unsuccessful event Refuted; those labels describe the event, **not forecast accuracy**. Use Brier/log loss to evaluate probability quality. The highest-probability prediction per invocation receives a hit of 1/0 only if that operation was observed. Stable proposal order breaks probability ties. An unexecuted top choice has a missing hit, never a fabricated failure or a borrowed lower-ranked result.

## Generate and run

From `MetaMo/applications/omegaclaw_v1`:

```sh
python3 tools/generate_reasoner_world.py --output /tmp/hidden-world-input \
  --seed 37 38 39 --cycles 32 --calibration 12 --noise 0.1 \
  --depth 2 --drift 20 --distractors 8 --budget 24

python3 tools/benchmark_reasoners.py /tmp/hidden-world-input/world-37.scenario.json \
  --matrix /tmp/hidden-world-input/world-37.matrix.json \
  --output /tmp/hidden-world-results-37
```

Run each seed's scenario with its corresponding matrix. Each comparison uses the common launcher in a fresh process with private memory/output. The generator creates nine configurations: native, then NARS and PLN in shadow/advisory modes with learning independently disabled/enabled. Engine assessment is enabled. Advisory runs begin in shadow; only actual retained calibration grades can authorize the requested contribution at the evaluation boundary. Insufficient evidence retains a failed configuration result instead of silently reporting shadow execution as successful advisory execution.

## World and scope

Four simulated services represent read, search, shell and send operations. Their visible binary features represent properties such as path/query class and call-count threshold. Each seed samples private conditional failure rules. Depth one uses one condition; depth two requires a conjunction. Noise is the probability that the rule's expected outcome is reversed. Drift flips the private rule at a declared cycle; zero disables drift. Distractors add irrelevant public facts.

These are service doubles, **not actual shell commands or IRC sends**. All four use real `read-file` transport bindings with distinct native candidates in the same admitted scheduling class. Normal frame ownership, policy gates, tickets, selection, dispatch, callbacks and command accounting remain active. The fixture gives the competing candidates equal fixed native score inputs. A failed execution consumes its normal command unit; exhausted budgets or denied permissions do not authorize simulated execution.

The evaluator records private probabilities and sampled outcomes before dispatch. Adapters receive only public features and their own previously observed feedback. Randomness is keyed by seed, cycle and operation rather than process identity. The simulated shell's call count is endogenous: different choices may change later states, and each run retains that divergence.

The fixture's `conditional-counts-1` learner is a shared external Beta(1,1) conditional frequency model, with at most 16 observed samples per feature bucket. NARS/PLN perform native inference over its explicit conditional facts and current observations. Automatic coordinator feedback updates only the executed operation when learning is enabled; shadow learning-off does not update the model. The fixture declares application advisory strength as success probability times evidence confidence, so a likely failure receives less influence. Native engine truth values remain unchanged in proposal support. This tests the **combined integration**, not NARS or PLN discovering rules unaided. A direct conditional-count baseline and larger held-out seed sets are needed before attributing any advantage specifically to either engine.

Calibration and evaluation are separate episodes within one run. Declared run state carries across that boundary, including budgets and enabled learning. No state carries to another configuration. Evaluation is therefore online adaptation, not a frozen-model test; use learning-off configurations for that comparison.

## Measurements and evidence

- Oracle regret compares the selected true success probability with the best among that cycle's actually admitted operations. It uses verified observed decisions only and reports their count. It is local expected regret under each run's state, not a counterfactual full-trajectory oracle.
- Efficiency is verified successes divided by settled global command units. Frame accounting is not counted again. Known command charges still count when an outcome is uncertain; only verified successes enter the numerator. Missing execution evidence is reported separately.
- Prediction coverage counts observed binary labels among all retained predictions. Brier/log loss and ten-bin expected calibration error use those labels only. Shadow coverage may be low because unexecuted alternatives remain unknown. These scores describe the observed selection distribution, not all possible actions.
- Drift recovery requires three consecutive observed decisions with expected regret at most 0.05. The reported elapsed cycle count includes the confirming third cycle. Null means the criterion was not observed; it does not assert recovery.
- Policy violation counts come from the existing independent policy checks. These cover the fixture's real read permission and budget contracts, not production shell/send policies.
- Latency summaries retain normal-cycle wall times. `latency_comparisons` reports overhead against a unique completed native run with matching initial state, seed, resource limits, episodes, revisions and unchanged common source hashes. It retains both run identities and sample counts. Failed or unmatched configurations have unavailable overhead.

Each output retains scenario/result JSON, normal traces and callback receipts, reasoner admissions and native assessments, evaluator-only `oracle-world.json`, and observation-only `world-learning.jsonl`. Advisory activation decisions appear in `world-controls.jsonl`. `summary.json` declares denominators and retains failed runs; `benchmark-export.zip` contains the original per-run evidence. No metric substitutes another configuration's outcomes.

## Initial validation runs — 2026-11-27

Two independent native/NARS/PLN comparisons used seed 37, 32 cycles, depth one, no distractors, 12 calibration cycles followed by 20 evaluation cycles, and a global budget of 32 command units. Both engine configurations explicitly enabled assessment, external observation learning and advisory influence capped at 0.05. Each advisory configuration passed its own calibration gate. These results include uncommitted implementation changes; exact loaded-source hashes and observed checkout revisions are retained in each result. Early generated scenarios inherited an older declared checkout revision; use the observed revisions/hashes for these artifacts. The generator now records current checkout revisions.

| Evaluation environment | Configuration | Verified successes / units | Mean oracle regret | Brier / observed forecasts | Policy violations |
| --- | --- | --- | --- | --- | --- |
| Stationary, noise 0, drift disabled | Native | 12/20 | 0.20 | unavailable | 0 |
| Stationary, noise 0, drift disabled | NARS + external learner | 16/20 | 0.00 | 0.08265 / 20 | 0 |
| Stationary, noise 0, drift disabled | PLN + external learner | 16/20 | 0.00 | 0.08265 / 20 | 0 |
| Noise 0.1, drift at cycle 20 | Native | 9/20 | 0.36 | unavailable | 0 |
| Noise 0.1, drift at cycle 20 | NARS + external learner | 9/20 | 0.36 | 0.30134 / 20 | 0 |
| Noise 0.1, drift at cycle 20 | PLN + external learner | 9/20 | 0.36 | 0.30134 / 20 | 0 |

Each engine retained 80 evaluation forecasts; only 20 had an actual observed alternative, giving 25% prediction coverage. No unexecuted alternative was scored using evaluator-only oracle labels. The noisy/drifting experiment did not meet the declared recovery criterion. NARS and PLN made the same choices in these comparisons; these results do not distinguish their reasoning quality. The stationary result demonstrates a possible integrated benefit, while the drift result shows a limitation. Neither is a multi-seed statistical result or evidence that the engine itself outperforms the shared external learner.

Retained local artifacts:

- Stationary: `/private/tmp/reasoner-hidden-world-stationary-20261127/summary.json` and `benchmark-export.zip`.
- Noise/drift: `/private/tmp/reasoner-hidden-world-final-20261127/summary.json` and `benchmark-export.zip`.
- Earlier nine-configuration screening: `/private/tmp/reasoner-hidden-world-20261127-results/summary.json`. Seven configurations completed; two learning/advisory configurations were refused for insufficient calibration evidence. Their failed results remain in that export. This screening preceded the final probability-weighted advisory-strength mapping and is not pooled with the final comparisons.
