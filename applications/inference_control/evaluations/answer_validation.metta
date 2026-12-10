(: AnswerValidationRun Type)
(: answerValidationRun
   (-> Symbol Symbol Symbol Number Number Symbol FeedbackBenchmarkOutcome Expression
       AnswerValidationRun))

(= (answerValidationEvaluate $policy $request $budget $threshold)
   (let $state (inferenceControlDefaultState)
        (case $policy
          ((defaultDynamic (inferenceEvaluateControlled $state $request $budget $threshold))
           (defaultFixed (inferenceEvaluateFixedState $state $request $budget $threshold))
           (thresholdDynamic (inferenceEvaluateThresholdAware $state $request $budget $threshold))
           (thresholdFixed (inferenceEvaluateThresholdAwareFixedState $state $request $budget $threshold))
           (confidenceFirst (inferenceEvaluateConfidence $request $budget $threshold))
           (queryRelevance (inferenceEvaluateRelevance $request $budget $threshold))))))

(= (answerValidationRules $trace)
   (if (== $trace ())
       ()
       (let (inferenceTraceStep $proposal $derived $state) (car-atom $trace)
            (cons-atom (inferenceProposalRule $proposal)
              (answerValidationRules (cdr-atom $trace))))))

(= (answerValidationResultRules
      (validationOk (inferenceEvaluation $policy $status $answer $applications $cost $trace)))
   (answerValidationRules $trace))
(= (answerValidationResultRules (validationError $code $details)) ())

(= (answerValidationCompare $name $order $budget $threshold $policy)
   (let* ((($expected $beliefs) (answerValidationFixture $name))
          ($request (inferenceQualityRequest $order (inferenceRequest AccessV $beliefs 0)))
          ($result (answerValidationEvaluate $policy $request $budget $threshold)))
         (answerValidationRun $name $expected $order $budget $threshold $policy
           (feedbackBenchmarkOutcomeFrom $expected $request $result)
           (answerValidationResultRules $result))))

(= (answerValidationGrid)
   (let* (($names (ANSWER_VALIDATION_CASES))
          ($orders (INFERENCE_QUALITY_ORDERS))
          ($budgets (ANSWER_VALIDATION_BUDGETS))
          ($thresholds (ANSWER_VALIDATION_CONFIDENCES))
          ($policies (ANSWER_VALIDATION_POLICIES)))
         (collapse
           (let* (($name (superpose $names))
                  ($order (superpose $orders))
                  ($budget (superpose $budgets))
                  ($threshold (superpose $thresholds))
                  ($policy (superpose $policies)))
                 (answerValidationCompare $name $order $budget $threshold $policy)))))

(= (answerValidationOutcomes $policy $budget $rows)
   (if (== $rows ())
       ()
       (let (answerValidationRun $name $expected $order $rowBudget $threshold $rowPolicy $outcome $rules)
            (car-atom $rows)
            (let $rest (answerValidationOutcomes $policy $budget (cdr-atom $rows))
                 (if (and (== $policy $rowPolicy) (== $budget $rowBudget))
                     (cons-atom $outcome $rest)
                     $rest)))))

(= (answerValidationSum $metric $outcomes)
   (if (== $outcomes ())
       0
       (+ (feedbackBenchmarkMetric (car-atom $outcomes) $metric)
          (answerValidationSum $metric (cdr-atom $outcomes)))))

(= (answerValidationSummary $policy $budget $rows)
   (let $outcomes (answerValidationOutcomes $policy $budget $rows)
        ((policy $policy) (budget $budget) (settings (length $outcomes))
         (correct (answerValidationSum correct $outcomes))
         (incorrect (answerValidationSum incorrect $outcomes))
         (unanswered (answerValidationSum unanswered $outcomes))
         (errors (answerValidationSum errors $outcomes))
         (applications (answerValidationSum applications $outcomes))
         (estimatedCost (answerValidationSum cost $outcomes))
         (freshProposals (answerValidationSum proposals $outcomes)))))

(= (answerValidationReport $rows)
   (let* (($policies (ANSWER_VALIDATION_POLICIES))
          ($budgets (ANSWER_VALIDATION_BUDGETS)))
         ((runs (length $rows))
          (summaries
            (collapse
              (let* (($policy (superpose $policies)) ($budget (superpose $budgets)))
                    (answerValidationSummary $policy $budget $rows))))
          (results $rows))))
