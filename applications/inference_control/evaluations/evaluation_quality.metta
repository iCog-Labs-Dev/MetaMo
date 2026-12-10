(: InferenceQualityCase Type)
(: inferenceQualityCase
   (-> Symbol InferenceRequest Number Number Symbol InferenceQualityCase))

(: InferenceQualityOutcome Type)
(: inferenceQualityOutcome
   (-> Symbol Number Number Symbol Number Number InferenceQualityOutcome))

(: InferenceQualityComparison Type)
(: inferenceQualityComparison
   (-> Symbol Symbol Symbol Number Number
       InferenceQualityOutcome InferenceQualityOutcome
       InferenceQualityOutcome InferenceQualityComparison))

(= (INFERENCE_QUALITY_CASES)
   (directAnswer lowPriorDeduction revisionEvidence weakEvidence
    conflictingEvidence negativeAlarm negativeAlarmCompetition
    verifiedAccess blockedAccess))
(= (INFERENCE_QUALITY_ORDERS) (original reversed))
(= (INFERENCE_QUALITY_STRENGTH_THRESHOLD) 0.5)

(= (inferenceQualityScenarioCase $case $scenario $budget $minimumConfidence $expected)
   (let (inferenceScenario $name $request $defaultBudget)
        (inferenceEvaluationScenario $scenario)
        (inferenceQualityCase $case $request $budget $minimumConfidence $expected)))

(= (inferenceQualityFixture $name)
   (case $name
     ((directAnswer
       (inferenceQualityScenarioCase directAnswer confidenceThreshold 1 0.7 positive))
      (lowPriorDeduction
       (inferenceQualityScenarioCase lowPriorDeduction lowPriorPaths 1 0.7 positive))
      (revisionEvidence
       (inferenceQualityScenarioCase revisionEvidence revisionThreshold 1 0.6 positive))
      (weakEvidence
       (inferenceQualityScenarioCase weakEvidence uncertainPremises 1 0.5 positive))
      (conflictingEvidence
       (inferenceQualityScenarioCase conflictingEvidence
         confidenceStrengthTradeoff 1 0.7 positive))
      (negativeAlarm
       (inferenceQualityCase negativeAlarm
         (inferenceRequest Alarm
           ((Sentence (NormalReading (stv 0.2 0.9)) (201))
            (Sentence ((Implication NormalReading Alarm) (stv 0.2 0.9)) (202))) 0)
         1 0.7 negative))
      (negativeAlarmCompetition
       (inferenceQualityCase negativeAlarmCompetition
         (inferenceRequest Alarm
           ((Sentence (NoisyReading (stv 0.3 0.8)) (211))
            (Sentence ((Implication NoisyReading Alarm) (stv 0.2 0.8)) (212))
            (Sentence (NormalReading (stv 0.2 0.9)) (213))
            (Sentence ((Implication NormalReading Alarm) (stv 0.2 0.8)) (214))) 0)
         1 0.7 negative))
      (verifiedAccess
       (inferenceQualityCase verifiedAccess
         (inferenceRequest AccessAllowed
           ((Sentence (IdentityVerified (stv 0.95 0.9)) (221))
            (Sentence ((Implication IdentityVerified AccessAllowed)
                       (stv 0.9 0.9)) (222))) 0)
         1 0.7 positive))
      (blockedAccess
       (inferenceQualityCase blockedAccess
         (inferenceRequest AccessAllowed
           ((Sentence (CredentialsInvalid (stv 0.9 0.9)) (231))
            (Sentence ((Implication CredentialsInvalid AccessAllowed)
                       (stv 0.05 0.9)) (232))) 0)
         1 0.7 negative)))))

(= (inferenceQualityDirection $strength)
   (if (>= $strength (INFERENCE_QUALITY_STRENGTH_THRESHOLD))
       positive negative))

(= (inferenceQualityClass $status $strength $expected)
   (if (== $status answered)
       (if (== (inferenceQualityDirection $strength) $expected)
           correct incorrect)
       unanswered))

(= (inferenceQualityOutcomeFrom $expected
      (validationOk
        (inferenceEvaluation $policy $status $answer $steps $cost $trace)))
   (case $answer
     ((((stv $strength $confidence) $evidence)
       (inferenceQualityOutcome
         $status $strength $confidence
         (inferenceQualityClass $status $strength $expected) $steps $cost))
      (() (inferenceQualityOutcome $status 0.0 0.0 unanswered $steps $cost)))))

(= (inferenceQualityOutcomeFrom $expected (validationError $code $details))
   (inferenceQualityOutcome (error $code $details) 0.0 0.0 error 0 0.0))

(= (inferenceQualityReverse $items)
   (if (== $items ())
       ()
       (append (inferenceQualityReverse (cdr-atom $items))
               ((car-atom $items)))))

(= (inferenceQualityRequest original $request) $request)
(= (inferenceQualityRequest reversed
      (inferenceRequest $query $beliefs $nextIndex))
   (inferenceRequest $query (inferenceQualityReverse $beliefs) $nextIndex))

(= (inferenceQualityCompare $order
      (inferenceQualityCase $name $originalRequest $budget $minimumConfidence $expected))
   (let $request (inferenceQualityRequest $order $originalRequest)
        (inferenceQualityComparison
          $name $order $expected $budget $minimumConfidence
          (inferenceQualityOutcomeFrom $expected
            (inferenceEvaluateControlled
              (inferenceControlDefaultState) $request $budget $minimumConfidence))
          (inferenceQualityOutcomeFrom $expected
            (inferenceEvaluatePremiseProxy
              (inferenceControlDefaultState) $request $budget $minimumConfidence))
          (inferenceQualityOutcomeFrom $expected
            (inferenceEvaluateThresholdAware
              (inferenceControlDefaultState) $request $budget $minimumConfidence)))))

(= (inferenceQualityCompare $case)
   (inferenceQualityCompare original $case))

(= (inferenceQualityOutcomeFor
      (inferenceQualityComparison
        $name $order $expected $budget $minimumConfidence $metamo $proxy $aware)
      $policy)
   (case $policy
     ((metamo $metamo)
      (premiseProxy $proxy)
      (thresholdAware $aware))))

(= (inferenceQualityMetric
      (inferenceQualityOutcome $status $strength $confidence $class $steps $cost)
      $metric)
   (case $metric
     ((correct (if (== $class correct) 1 0))
      (incorrect (if (== $class incorrect) 1 0))
      (unanswered (if (== $class unanswered) 1 0))
      (errors (if (== $class error) 1 0))
      (applications $steps)
      (estimatedCost $cost))))

(= (inferenceQualitySum $policy $metric $comparisons)
   (if (== $comparisons ())
       0
       (+ (inferenceQualityMetric
            (inferenceQualityOutcomeFor (car-atom $comparisons) $policy)
            $metric)
          (inferenceQualitySum $policy $metric (cdr-atom $comparisons)))))

(= (inferenceQualityComparisons)
   (let* (($cases (INFERENCE_QUALITY_CASES))
          ($orders (INFERENCE_QUALITY_ORDERS)))
        (collapse
          (let* (($name (superpose $cases))
                 ($order (superpose $orders)))
                (inferenceQualityCompare
                  $order (inferenceQualityFixture $name))))))

(= (inferenceQualitySummaryFor $policy $comparisons)
   ($policy
     (correct (inferenceQualitySum $policy correct $comparisons))
     (incorrect (inferenceQualitySum $policy incorrect $comparisons))
     (unanswered (inferenceQualitySum $policy unanswered $comparisons))
     (errors (inferenceQualitySum $policy errors $comparisons))
     (applications (inferenceQualitySum $policy applications $comparisons))
     (estimatedCost (inferenceQualitySum $policy estimatedCost $comparisons))))

(= (inferenceQualitySummary $comparisons)
   ((inferenceQualitySummaryFor metamo $comparisons)
    (inferenceQualitySummaryFor premiseProxy $comparisons)
    (inferenceQualitySummaryFor thresholdAware $comparisons)))

(= (inferenceQualityForOrder $order $comparisons)
   (if (== $comparisons ())
       ()
       (let (inferenceQualityComparison
              $name $currentOrder $expected $budget $minimumConfidence
              $metamo $proxy $aware)
            (car-atom $comparisons)
            (if (== $order $currentOrder)
                (cons-atom (car-atom $comparisons)
                  (inferenceQualityForOrder $order (cdr-atom $comparisons)))
                (inferenceQualityForOrder $order (cdr-atom $comparisons))))))

(= (inferenceQualityReport $comparisons)
   ((cases (length $comparisons))
    (summary (inferenceQualitySummary $comparisons))
    (byOrder
      ((original (inferenceQualitySummary
                   (inferenceQualityForOrder original $comparisons)))
       (reversed (inferenceQualitySummary
                   (inferenceQualityForOrder reversed $comparisons)))))
    (results $comparisons)))
