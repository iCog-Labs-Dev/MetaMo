!(import! &self ../../../core/validation)
!(import! &self ../../../core/schema)
!(import! &self ../../../core/features)
!(import! &self ../../../core/state)
!(import! &self ../../../core/helper)
!(import! &self "../../../core/helpers.py")
!(import! &self ../../../core/runtime)
!(import! &self ../../common/openpsi_conventions)
!(import! &self ../../../openpsi/profile)
!(import! &self ../../../openpsi/appraisal)
!(import! &self ../../../magus/correlation)
!(import! &self ../../../magus/profile)
!(import! &self ../../../magus/goal_change)
!(import! &self ../../../magus/decision)
!(import! &self ../../../dynamics/stability)
!(import! &self ../../../dynamics/coherence)
!(import! &self ../../../category/diagnostics)
!(import! &self ../../../category/functors)
!(import! &self ../../../category/bimonad)
!(import! &self ../schema)
!(import! &self ../state)
!(import! &self ../pln)
!(import! &self ../stimulus)
!(import! &self ../planning)
!(import! &self ../appraisal_profile)
!(import! &self ../decision_profile)
!(import! &self ../selection)
!(import! &self ../bundle)
!(import! &self ../execution)
!(import! &self ../outcome)
!(import! &self ../reasoning_loop)
!(import! &self ../evaluations/evaluation)
!(import! &self ../evaluations/evaluation_scenarios)
!(import! &self ../evaluations/evaluation_quality)
!(import! &self ../evaluations/evaluation_feedback)

(= (plnTermStv EvalA) (stv 0.2 0.9))
(= (plnTermStv EvalB) (stv 0.3 0.9))
(= (plnTermStv EvalC) (stv 0.4 0.9))
(= (plnTermStv EvalD) (stv 0.5 0.9))
(= (plnTermStv LowA) (stv 0.2 0.9))
(= (plnTermStv LowB) (stv 0.3 0.4))
(= (plnTermStv LowC) (stv 0.5 0.9))
(= (plnTermStv HighB) (stv 0.4 0.9))


(= (thresholdFeedbackTestRequest $name)
   (let (inferenceScenario $scenario $request $budget)
        (inferenceEvaluationScenario $name)
        $request))

(= (thresholdFeedbackTestRun $selection $budget $threshold)
   (validationValue
     (inferenceEvaluateFixedState $selection (inferenceControlDefaultState)
       (thresholdFeedbackTestRequest feedbackTradeoff) $budget $threshold)))

(= (thresholdFeedbackTestStates $trace)
   (if (== $trace ())
       ()
       (let (inferenceTraceStep $proposal $derived $state) (car-atom $trace)
            (cons-atom $state (thresholdFeedbackTestStates (cdr-atom $trace))))))

!(test (inferenceEvaluationSummary (thresholdFeedbackTestRun thresholdAware 2 0.7))
       ((policy thresholdAwareFixedState) (status answered)
        (answer ((stv 0.578125 0.8) (111 112 114)))
        (ruleApplications 2) (estimatedCost 1.5)))
!(test (thresholdFeedbackTestStates
         (inferenceEvaluationField (thresholdFeedbackTestRun thresholdAware 2 0.7) trace))
       ((inferenceControlDefaultState) (inferenceControlDefaultState)))
!(test (== (thresholdFeedbackTestStates
            (inferenceEvaluationField
              (validationValue
                (inferenceEvaluateThresholdAware (inferenceControlDefaultState)
                  (thresholdFeedbackTestRequest feedbackTradeoff) 2 0.7)) trace))
          ((inferenceControlDefaultState) (inferenceControlDefaultState)))
       False)
!(test (feedbackBenchmarkPairMetric
         (feedbackBenchmarkCompare thresholdAware scenario feedbackTradeoff original 2 0.7)
         bothSolved) 1)
!(test (feedbackBenchmarkPairMetric
         (feedbackBenchmarkCompare thresholdAware scenario feedbackTradeoff reversed 2 0.8)
         bothSolved) 1)
!(test (feedbackBenchmarkPairMetric
         (feedbackBenchmarkCompare thresholdAware scenario feedbackTradeoff original 2 0.5)
         dynamicCost) 1.25)
!(test (feedbackBenchmarkPairMetric
         (feedbackBenchmarkCompare thresholdAware scenario feedbackTradeoff original 2 0.5)
         fixedCost) 1.5)
!(test (inferenceEvaluationField (thresholdFeedbackTestRun thresholdAware 1 0.7) status)
       budgetExhausted)
!(test (inferenceEvaluateThresholdAwareFixedState (inferenceControlDefaultState)
         (thresholdFeedbackTestRequest feedbackTradeoff) -1 0.7)
       (validationError invalid-step-budget -1))
!(test (inferenceEvaluateThresholdAwareFixedState (inferenceControlDefaultState)
         (thresholdFeedbackTestRequest feedbackTradeoff) 2 1.1)
       (validationError invalid-minimum-confidence 1.1))
!(test (inferenceEvaluationField
         (validationValue
           (inferenceEvaluateThresholdAwareFixedState (inferenceControlDefaultState)
             (thresholdFeedbackTestRequest initialAnswer) 0 0.5)) applications)
       0)
!(test (inferenceEvaluationField
         (validationValue
           (inferenceEvaluateThresholdAwareFixedState (inferenceControlDefaultState)
             (thresholdFeedbackTestRequest overlappingEvidence) 3 0.5)) status)
       noCandidates)
!(test (feedbackBenchmarkSelectionChanges () ()) ())
!(test (feedbackBenchmarkMetric
         (feedbackBenchmarkOutcomeFor
           (feedbackBenchmarkCompare thresholdAware quality conflictingEvidence original 1 0.7)
           metamo) incorrect)
       1)
!(test (feedbackBenchmarkMetric
         (feedbackBenchmarkOutcomeFor
           (feedbackBenchmarkCompare thresholdAware quality conflictingEvidence original 1 0.7)
           fixedState) incorrect)
       1)
!(test (length
         (feedbackBenchmarkSelectionChanges
           ((feedbackBenchmarkCompare default scenario feedbackTradeoff original 2 0.7))
           ((feedbackBenchmarkCompare thresholdAware scenario feedbackTradeoff original 2 0.7))))
       1)
