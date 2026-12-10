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

(= (plnTermStv EvalA) (stv 0.2 0.9))
(= (plnTermStv EvalB) (stv 0.3 0.9))
(= (plnTermStv EvalC) (stv 0.4 0.9))
(= (plnTermStv EvalD) (stv 0.5 0.9))
(= (plnTermStv LowA) (stv 0.2 0.9))
(= (plnTermStv LowB) (stv 0.3 0.4))
(= (plnTermStv LowC) (stv 0.5 0.9))
(= (plnTermStv HighB) (stv 0.4 0.9))

(: ThresholdPolicyOutcome Type)
(: thresholdPolicyOutcome
   (-> Expression Number Number Number Number ThresholdPolicyOutcome))
(: ThresholdPolicyPair Type)
(: thresholdPolicyPair
   (-> Symbol Symbol Number Number ThresholdPolicyOutcome ThresholdPolicyOutcome
       ThresholdPolicyPair))

(= (thresholdPolicyAnswerStrength ((stv $strength $confidence) $evidence))
   $strength)
(= (thresholdPolicyAnswerStrength ()) 0.0)
(= (thresholdPolicyAnswerConfidence ((stv $strength $confidence) $evidence))
   $confidence)
(= (thresholdPolicyAnswerConfidence ()) 0.0)

(= (thresholdPolicyOutcomeFrom
      (validationOk
        (inferenceEvaluation $policy $status $answer $steps $cost $trace)))
   (thresholdPolicyOutcome
     $status (thresholdPolicyAnswerStrength $answer)
     (thresholdPolicyAnswerConfidence $answer) $steps $cost))
(= (thresholdPolicyOutcomeFrom (validationError $code $details))
   (thresholdPolicyOutcome (error $code) 0.0 0.0 0 0.0))

(= (thresholdPolicyReverse $items)
   (if (== $items ())
       ()
       (append (thresholdPolicyReverse (cdr-atom $items))
               ((car-atom $items)))))

(= (thresholdPolicyRequest original $request) $request)
(= (thresholdPolicyRequest reversed
      (inferenceRequest $query $beliefs $nextIndex))
   (inferenceRequest $query (thresholdPolicyReverse $beliefs) $nextIndex))

(= (thresholdPolicyCompare $order $scenario $budget $minimumConfidence)
   (let (inferenceScenario $name $originalRequest $defaultBudget)
        (inferenceEvaluationScenario $scenario)
        (let $request (thresholdPolicyRequest $order $originalRequest)
             (thresholdPolicyPair $scenario $order $budget $minimumConfidence
               (thresholdPolicyOutcomeFrom
                 (inferenceEvaluatePremiseProxy
                   (inferenceControlDefaultState) $request $budget $minimumConfidence))
               (thresholdPolicyOutcomeFrom
                 (inferenceEvaluateThresholdAware
                   (inferenceControlDefaultState) $request $budget $minimumConfidence))))))

(= (THRESHOLD_POLICY_ORDERS) (original reversed))
(= (THRESHOLD_POLICY_BUDGETS) (1 2 3))
(= (THRESHOLD_POLICY_CONFIDENCES) (0.5 0.6 0.7 0.8))

(= (thresholdPolicyGrid)
   (let* (($scenarios (INFERENCE_EVALUATION_SCENARIOS))
          ($orders (THRESHOLD_POLICY_ORDERS))
          ($budgets (THRESHOLD_POLICY_BUDGETS))
          ($confidences (THRESHOLD_POLICY_CONFIDENCES)))
         (collapse
           (let* (($scenario (superpose $scenarios))
                  ($order (superpose $orders))
                  ($budget (superpose $budgets))
                  ($minimumConfidence (superpose $confidences)))
                 (thresholdPolicyCompare $order $scenario $budget $minimumConfidence)))))

(= (thresholdPolicyIsError $status)
   (case $status (((error $code) 1) ($_ 0))))

(= (thresholdPolicyMetric
      (thresholdPolicyPair $scenario $order $budget $minimumConfidence
        (thresholdPolicyOutcome $proxyStatus $proxyStrength $proxyConfidence
                                $proxySteps $proxyCost)
        (thresholdPolicyOutcome $awareStatus $awareStrength $awareConfidence
                                $awareSteps $awareCost))
      $metric)
   (case $metric
     ((gain (if (and (== $awareStatus answered)
                     (== (== $proxyStatus answered) False)) 1 0))
      (regression (if (and (== $proxyStatus answered)
                           (== (== $awareStatus answered) False)) 1 0))
      (changed (if (== ($proxyStatus $proxyStrength $proxyConfidence
                        $proxySteps $proxyCost)
                       ($awareStatus $awareStrength $awareConfidence
                        $awareSteps $awareCost)) 0 1))
      (lowerStrength
        (if (and (> $proxyConfidence 0.0)
                 (and (> $awareConfidence 0.0)
                      (< $awareStrength $proxyStrength))) 1 0))
      (errors (if (> (+ (thresholdPolicyIsError $proxyStatus)
                        (thresholdPolicyIsError $awareStatus)) 0) 1 0))
      (proxyAnswered (if (== $proxyStatus answered) 1 0))
      (awareAnswered (if (== $awareStatus answered) 1 0))
      (proxySteps $proxySteps)
      (awareSteps $awareSteps)
      (proxyCost $proxyCost)
      (awareCost $awareCost))))

(= (thresholdPolicySum $metric $pairs)
   (if (== $pairs ())
       0
       (+ (thresholdPolicyMetric (car-atom $pairs) $metric)
          (thresholdPolicySum $metric (cdr-atom $pairs)))))

(= (thresholdPolicyScenarios $metric $pairs)
   (if (== $pairs ())
       ()
       (let (thresholdPolicyPair $scenario $order $budget $minimumConfidence
                                  $proxy $aware)
            (car-atom $pairs)
            (if (> (thresholdPolicyMetric (car-atom $pairs) $metric) 0)
                (cons-atom $scenario
                  (thresholdPolicyScenarios $metric (cdr-atom $pairs)))
                (thresholdPolicyScenarios $metric (cdr-atom $pairs))))))

(= (thresholdPolicyChangedRows $pairs)
   (if (== $pairs ())
       ()
       (let (thresholdPolicyPair $scenario $order $budget $minimumConfidence
                                  $proxy $aware)
            (car-atom $pairs)
            (if (== $proxy $aware)
                (thresholdPolicyChangedRows (cdr-atom $pairs))
                (cons-atom
                  (($scenario $order $budget $minimumConfidence)
                   (premiseProxy $proxy) (thresholdAware $aware))
                  (thresholdPolicyChangedRows (cdr-atom $pairs)))))))

(= (thresholdPolicyReport $pairs)
   ((summary
      ((cases (length $pairs))
       (gains (thresholdPolicySum gain $pairs))
       (gainScenarios (list_to_set (thresholdPolicyScenarios gain $pairs)))
       (regressions (thresholdPolicySum regression $pairs))
       (changed (thresholdPolicySum changed $pairs))
       (lowerStrength (thresholdPolicySum lowerStrength $pairs))
       (lowerStrengthScenarios
         (list_to_set (thresholdPolicyScenarios lowerStrength $pairs)))
       (errors (thresholdPolicySum errors $pairs))
       (answers (premiseProxy (thresholdPolicySum proxyAnswered $pairs))
                (thresholdAware (thresholdPolicySum awareAnswered $pairs)))
       (applications (premiseProxy (thresholdPolicySum proxySteps $pairs))
                     (thresholdAware (thresholdPolicySum awareSteps $pairs)))
       (estimatedCost (premiseProxy (thresholdPolicySum proxyCost $pairs))
                      (thresholdAware (thresholdPolicySum awareCost $pairs)))))
    (changedCases (thresholdPolicyChangedRows $pairs))))

!(thresholdPolicyReport (thresholdPolicyGrid))
