(= (BOUNDED_SEARCH_CASES)
   ((distractors 0) (distractors 8) (distractors 32) (distractors 128)
    (branching 2) (branching 4) (branching 8) (branching 16)))
(= (BOUNDED_SEARCH_MODES) (exhaustive ordered bounded tight))
(= (boundedSearchLimits ordered) (1000000 1000000))
(= (boundedSearchLimits bounded) (512 16))
(= (boundedSearchLimits tight) (64 1))

(= (boundedSearchEvaluation
      (validationOk (inferenceBoundedRun
        (inferenceRun $status $steps $request $answer $state $history) $work)))
   (let $trace (inferenceOutcomeTrace $history)
        (validationOk (inferenceEvaluation bounded $status $answer $steps
                        (inferenceTraceCost $trace) $trace))))
(= (boundedSearchEvaluation (validationError $code $details))
   (validationError $code $details))

(= (boundedSearchRun $mode $request $budget $threshold)
   (let ($pairs $candidates) (boundedSearchLimits $mode)
        (inferenceControlRunBounded (inferenceControlDefaultState)
          $request $budget $threshold $pairs $candidates)))

(= (boundedSearchEvaluate $mode $request $budget $threshold)
   (if (== $mode exhaustive)
       (inferenceEvaluateControlled (inferenceControlDefaultState) $request $budget $threshold)
       (boundedSearchEvaluation (boundedSearchRun $mode $request $budget $threshold))))

(= (boundedSearchProfile $mode $family $size $order)
   (let $request (inferenceQualityRequest $order (scalingRequest $family $size))
        (if (== $mode exhaustive)
            (let $evaluation (scalingEvaluate defaultDynamic $request)
                  (case $evaluation
                    (((validationOk (inferenceEvaluation $policy $status $answer $steps $cost $trace))
                      (let (searchBenchmarkWork $pairs $proposals $peak $finalBeliefs)
                           (searchBenchmarkTraceWork (inferenceRequestBeliefs $request) () $trace)
                           (boundedSearchRow $mode $family $size $order
                             (scalingResultFrom $evaluation)
                             (inferenceSearchWork $pairs $proposals $peak 0))))
                     ((validationError $code $details) (validationError $code $details)))))
            (let $result (boundedSearchRun $mode $request (SCALING_BUDGET) (SCALING_CONFIDENCE))
                 (case $result
                   (((validationOk (inferenceBoundedRun $run $work))
                     (boundedSearchRow $mode $family $size $order
                       (scalingResultFrom (boundedSearchEvaluation $result)) $work))
                    ((validationError $code $details) (validationError $code $details))))))))

(= (boundedSearchGrid)
   (let* (($cases (BOUNDED_SEARCH_CASES)) ($modes (BOUNDED_SEARCH_MODES)))
         (collapse
           (let* ((($family $size) (superpose $cases))
                  ($order (superpose (original reversed))) ($mode (superpose $modes)))
                 (boundedSearchProfile $mode $family $size $order)))))

(= (boundedSearchQualityGrid)
   (let* (($names (ANSWER_VALIDATION_CASES)) ($modes (BOUNDED_SEARCH_MODES)))
         (collapse
           (let* (($name (superpose $names)) ($order (superpose (original reversed)))
                  ($threshold (superpose (0.7 0.85))) ($mode (superpose $modes))
                  (($expected $beliefs) (answerValidationFixture $name))
                  ($request (inferenceQualityRequest $order (inferenceRequest AccessV $beliefs 0)))
                  ($result (boundedSearchEvaluate $mode $request 3 $threshold)))
                 (boundedSearchQuality $mode $name $order $threshold
                   (inferenceQualityOutcomeFrom $expected $result))))))
