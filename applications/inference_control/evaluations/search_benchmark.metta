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

!(import! &self ../evaluations/search_work)

(= (SEARCH_BENCHMARK_DISTRACTORS) (0 2 4 8 16))
(= (SEARCH_BENCHMARK_BUDGETS) (1 2 3))
(= (SEARCH_BENCHMARK_CONFIDENCE) 0.7)

(= (searchBenchmarkEvaluation $policy $request $budget $minimumConfidence)
   (case $policy
     ((metamo (inferenceEvaluateControlled
                (inferenceControlDefaultState) $request $budget
                $minimumConfidence))
      (thresholdAware (inferenceEvaluateThresholdAware
                        (inferenceControlDefaultState) $request $budget
                        $minimumConfidence))
      (confidenceFirst (inferenceEvaluateConfidence
                         $request $budget $minimumConfidence))
      (queryRelevance (inferenceEvaluateRelevance
                        $request $budget $minimumConfidence)))))

(= (searchBenchmarkAnswerClass $status $answer)
   (if (== $status answered)
       (case $answer
         ((((stv $strength $confidence) $evidence)
           (if (>= $strength 0.5) correct incorrect))
          ($_ unanswered)))
       unanswered))

(= (searchBenchmarkResult $policy $request $budget $minimumConfidence)
   (case (searchBenchmarkEvaluation $policy $request $budget $minimumConfidence)
     (((validationOk
         (inferenceEvaluation $name $status $answer $applications $cost $trace))
       (let (searchBenchmarkWork $pairChecks $proposals $peak $finalBeliefs)
            (searchBenchmarkTraceWork
              (inferenceRequestBeliefs $request) () $trace)
            ($policy $status
             (searchBenchmarkAnswerClass $status $answer)
             (applications $applications)
             (estimatedCost $cost)
             (pairChecks $pairChecks)
             (freshProposals $proposals)
             (peakProposals $peak)
             (finalBeliefs $finalBeliefs))))
      ((validationError $code $details)
       ($policy (error $code $details))))))

(= (searchBenchmarkResult $policy $request $budget)
   (searchBenchmarkResult
     $policy $request $budget (SEARCH_BENCHMARK_CONFIDENCE)))

(= (searchBenchmarkRow $distractors $budget)
   (let $request (searchBenchmarkRequest $distractors)
        ((distractors $distractors)
         (initialBeliefs (length (inferenceRequestBeliefs $request)))
         (budget $budget)
         (metamo (searchBenchmarkResult metamo $request $budget))
         (thresholdAware (searchBenchmarkResult thresholdAware $request $budget))
         (confidenceFirst (searchBenchmarkResult confidenceFirst $request $budget))
         (queryRelevance (searchBenchmarkResult queryRelevance $request $budget)))))

(= (searchBenchmarkGrid)
   (let* (($sizes (SEARCH_BENCHMARK_DISTRACTORS))
          ($budgets (SEARCH_BENCHMARK_BUDGETS)))
         (collapse
           (let* (($size (superpose $sizes))
                  ($budget (superpose $budgets)))
                 (searchBenchmarkRow $size $budget)))))

(= (searchBenchmarkScenarioRow $name $budget $minimumConfidence)
   (let (inferenceScenario $scenario $request $defaultBudget)
        (inferenceEvaluationScenario $name)
        ((scenario $name)
         (budget $budget)
         (minimumConfidence $minimumConfidence)
         (metamo (searchBenchmarkResult metamo $request $budget $minimumConfidence))
         (thresholdAware (searchBenchmarkResult thresholdAware $request $budget $minimumConfidence))
         (confidenceFirst (searchBenchmarkResult confidenceFirst $request $budget $minimumConfidence))
         (queryRelevance (searchBenchmarkResult queryRelevance $request $budget $minimumConfidence)))))

!(test (length (searchBenchmarkDistractors 16)) 32)
!(test (searchBenchmarkResult metamo (searchBenchmarkRequest 16) 3)
       (metamo answered correct (applications 1) (estimatedCost 0.25)
        (pairChecks 1156) (freshProposals 17) (peakProposals 17)
        (finalBeliefs 35)))
!(test (searchBenchmarkResult confidenceFirst (searchBenchmarkRequest 16) 3)
       (confidenceFirst budgetExhausted unanswered
        (applications 3) (estimatedCost 0.75)
        (pairChecks 3677) (freshProposals 48) (peakProposals 17)
        (finalBeliefs 37)))

!(searchBenchmarkGrid)
!(searchBenchmarkScenarioRow competingPaths 1 0.7)
!(searchBenchmarkScenarioRow irrelevantBeliefs 1 0.5)
