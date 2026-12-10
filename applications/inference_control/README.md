# Inference Control

This application uses MetaMo to choose which Probabilistic Logic Networks (PLN)
inference to execute next. It directs a limited reasoning budget toward answering
a query, using relevance, evidence quality, novelty, cost, and risk.

PLN computes each conclusion's strength and confidence and tracks its evidence.
Supported rules are deduction, induction, abduction, revision, and modus ponens.

## How it works

1. Receive a query, beliefs, and reasoning limits.
2. Generate candidate inferences from matching premises.
3. Use MetaMo's goals and modulators to select a candidate.
4. Apply the PLN rule and update the beliefs and controller state.
5. Repeat until an answer meets the confidence threshold, a budget is exhausted,
   or no unused inference is available.

The result includes the answer, its strength and confidence, the reasoning
history, and the reason the run stopped. Meeting the confidence threshold does
not guarantee that the answer is correct.

## Search modes

- **Exhaustive:** generate all applicable unused proposals before selection.
- **Bounded:** examine query-related premises first, with a total pair-check
  budget and a candidate limit per step. This controls proposal-generation work.

Both modes limit executed inference steps. Tight search limits can miss useful
paths; budget exhaustion does not mean the query is unanswerable.

## Run

Use your MeTTa runtime's `run.sh` launcher. File paths below are relative to the
`MetaMo` directory.

Run the reasoning examples and compare selection policies:

```sh
sh run.sh applications/inference_control/evaluations/comparison.metta
```

Compare exhaustive and bounded search:

```sh
sh run.sh applications/inference_control/evaluations/bounded_search_benchmark.metta
```

Run the bounded-search tests:

```sh
sh run.sh applications/inference_control/tests/proposal_search_tests.metta
```

## Evaluations

[evaluations/](evaluations/) contains benchmarks for answer quality, feedback,
search growth, and resource use. [tests/](tests/) contains regression tests.
See the [answer-validation protocol](evaluations/answer_validation_protocol.md)
and [scaling protocol](evaluations/scaling_protocol.md) for experiment details.
