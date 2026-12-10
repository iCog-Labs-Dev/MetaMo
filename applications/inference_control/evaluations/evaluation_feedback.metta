(: FeedbackBenchmarkOutcome Type)
(: feedbackBenchmarkOutcome
   (-> Expression Expression Symbol Number Number Number FeedbackBenchmarkOutcome))
(: FeedbackBenchmarkPair Type)
(: feedbackBenchmarkPair
   (-> Symbol Symbol Symbol Symbol Number Number
       FeedbackBenchmarkOutcome FeedbackBenchmarkOutcome FeedbackBenchmarkPair))

(= (FEEDBACK_BENCHMARK_BUDGETS) (1 2 3))
(= (FEEDBACK_BENCHMARK_CONFIDENCES) (0.5 0.6 0.7 0.8))
(= (FEEDBACK_BENCHMARK_GROUPS) (scenario quality))

(= (feedbackBenchmarkInput scenario $name)
   (let (inferenceScenario $scenario $request $budget)
        (inferenceEvaluationScenario $name)
        ($request unlabeled)))
(= (feedbackBenchmarkInput quality $name)
   (let (inferenceQualityCase $case $request $budget $threshold $expected)
        (inferenceQualityFixture $name)
        ($request $expected)))

;; Replay counts fresh proposals for each executed step; it adds no rule applications.
(= (feedbackBenchmarkProposals $beliefs $attempted $trace)
   (if (== $trace ())
       0
       (let* (($proposals (inferenceControlFreshProposals
                            (plnPropose $beliefs) $attempted))
              ((inferenceTraceStep $proposal $derived $state) (car-atom $trace)))
             (+ (length $proposals)
                (feedbackBenchmarkProposals
                  (list_to_set (append $beliefs ($derived)))
                  (append $attempted ($proposal)) (cdr-atom $trace))))))

(= (feedbackBenchmarkOutcomeFrom $expected $request $result)
   (case $result
     (((validationOk
         (inferenceEvaluation $policy $status $answer $applications $cost $trace))
       (let (inferenceQualityOutcome $qualityStatus $strength $confidence
                                    $class $steps $qualityCost)
            (inferenceQualityOutcomeFrom $expected $result)
            (feedbackBenchmarkOutcome
              $status $answer (if (== $expected unlabeled) unlabeled $class)
              $applications $cost
              (feedbackBenchmarkProposals
                (inferenceRequestBeliefs $request) () $trace))))
      ((validationError $code $details)
       (feedbackBenchmarkOutcome (error $code $details) () error 0 0.0 0)))))

(= (feedbackBenchmarkCompare $group $name $order $budget $threshold)
   (feedbackBenchmarkCompare default $group $name $order $budget $threshold))

(= (feedbackBenchmarkCompare $selection $group $name $order $budget $threshold)
   (let* ((($originalRequest $expected) (feedbackBenchmarkInput $group $name))
          ($request (inferenceQualityRequest $order $originalRequest)))
         (feedbackBenchmarkPair $group $name $order $expected $budget $threshold
           (feedbackBenchmarkOutcomeFrom $expected $request
             (case $selection
               ((default (inferenceEvaluateControlled
                           (inferenceControlDefaultState) $request $budget $threshold))
                (thresholdAware (inferenceEvaluateThresholdAware
                                  (inferenceControlDefaultState) $request $budget $threshold)))))
           (feedbackBenchmarkOutcomeFrom $expected $request
             (inferenceEvaluateFixedState
               $selection (inferenceControlDefaultState) $request $budget $threshold)))))

(= (feedbackBenchmarkGridFor $group $names)
   (feedbackBenchmarkGridFor default $group $names))

(= (feedbackBenchmarkGridFor $selection $group $names)
   (let* (($orders (INFERENCE_QUALITY_ORDERS))
          ($budgets (FEEDBACK_BENCHMARK_BUDGETS))
          ($thresholds (FEEDBACK_BENCHMARK_CONFIDENCES)))
         (collapse
           (let* (($name (superpose $names))
                  ($order (superpose $orders))
                  ($budget (superpose $budgets))
                  ($threshold (superpose $thresholds)))
                 (feedbackBenchmarkCompare $selection $group $name $order $budget $threshold)))))

(= (feedbackBenchmarkGrid)
   (feedbackBenchmarkGrid default))

(= (feedbackBenchmarkGrid $selection)
   (append
     (feedbackBenchmarkGridFor $selection scenario (INFERENCE_EVALUATION_SCENARIOS))
     (feedbackBenchmarkGridFor $selection quality (INFERENCE_QUALITY_CASES))))

(= (feedbackBenchmarkOutcomeFor
      (feedbackBenchmarkPair $group $name $order $expected $budget $threshold
                             $dynamic $fixed) $policy)
   (case $policy ((metamo $dynamic) (fixedState $fixed))))

(= (feedbackBenchmarkMetric
      (feedbackBenchmarkOutcome $status $answer $quality $applications $cost $proposals)
      $metric)
   (case $metric
     ((answered (if (== $status answered) 1 0))
      (correct (if (== $quality correct) 1 0))
      (incorrect (if (== $quality incorrect) 1 0))
      (unanswered (if (== $quality unanswered) 1 0))
      (errors (if (== $quality error) 1 0))
      (applications $applications)
      (cost $cost)
      (proposals $proposals))))

(= (feedbackBenchmarkPairMetric $pair $metric)
   (let* (($dynamic (feedbackBenchmarkOutcomeFor $pair metamo))
          ($fixed (feedbackBenchmarkOutcomeFor $pair fixedState))
          ($dynamicAnswered (feedbackBenchmarkMetric $dynamic answered))
          ($fixedAnswered (feedbackBenchmarkMetric $fixed answered))
          ($both (* $dynamicAnswered $fixedAnswered)))
         (case $metric
           ((dynamicWins (* $dynamicAnswered (- 1 $fixedAnswered)))
            (fixedWins (* $fixedAnswered (- 1 $dynamicAnswered)))
            (bothSolved $both)
            (bothUnanswered (* (- 1 $dynamicAnswered) (- 1 $fixedAnswered)))
            (dynamicApplications (* $both (feedbackBenchmarkMetric $dynamic applications)))
            (fixedApplications (* $both (feedbackBenchmarkMetric $fixed applications)))
            (dynamicCost (* $both (feedbackBenchmarkMetric $dynamic cost)))
            (fixedCost (* $both (feedbackBenchmarkMetric $fixed cost)))
            (dynamicProposals (* $both (feedbackBenchmarkMetric $dynamic proposals)))
            (fixedProposals (* $both (feedbackBenchmarkMetric $fixed proposals)))))))

(= (feedbackBenchmarkSum $policy $metric $rows)
   (if (== $rows ())
       0
       (+ (if (== $policy paired)
              (feedbackBenchmarkPairMetric (car-atom $rows) $metric)
              (feedbackBenchmarkMetric
                (feedbackBenchmarkOutcomeFor (car-atom $rows) $policy) $metric))
          (feedbackBenchmarkSum $policy $metric (cdr-atom $rows)))))

(= (feedbackBenchmarkRows $group $budget $rows)
   (if (== $rows ())
       ()
       (let (feedbackBenchmarkPair $rowGroup $name $order $expected
                                   $rowBudget $threshold $dynamic $fixed)
            (car-atom $rows)
            (if (and (== $group $rowGroup) (== $budget $rowBudget))
                (cons-atom (car-atom $rows)
                  (feedbackBenchmarkRows $group $budget (cdr-atom $rows)))
                (feedbackBenchmarkRows $group $budget (cdr-atom $rows))))))

(= (feedbackBenchmarkRatio $value $count)
   (if (== $count 0) unavailable (/ (* 1.0 $value) $count)))

(= (feedbackBenchmarkQualitySummary $group $policy $rows)
   (if (== $group quality)
       ((correctAccepted (feedbackBenchmarkSum $policy correct $rows))
        (incorrectAccepted (feedbackBenchmarkSum $policy incorrect $rows))
        (unanswered (feedbackBenchmarkSum $policy unanswered $rows)))
       unavailable))

(= (feedbackBenchmarkPolicySummary $group $policy $rows)
   ($policy
     (answered (feedbackBenchmarkSum $policy answered $rows))
     (successRate (feedbackBenchmarkRatio
                    (feedbackBenchmarkSum $policy answered $rows) (length $rows)))
     (answerQuality (feedbackBenchmarkQualitySummary $group $policy $rows))
     (errors (feedbackBenchmarkSum $policy errors $rows))
     (applications (feedbackBenchmarkSum $policy applications $rows))
     (estimatedCost (feedbackBenchmarkSum $policy cost $rows))
     (freshProposals (feedbackBenchmarkSum $policy proposals $rows))))

(= (feedbackBenchmarkBudgetSummary $group $budget $rows)
   (let* (($selected (feedbackBenchmarkRows $group $budget $rows))
          ($both (feedbackBenchmarkSum paired bothSolved $selected)))
         ((group $group) (budget $budget) (cases (length $selected))
          (feedbackBenchmarkPolicySummary $group metamo $selected)
          (feedbackBenchmarkPolicySummary $group fixedState $selected)
          (paired
            ((dynamicWins (feedbackBenchmarkSum paired dynamicWins $selected))
             (fixedWins (feedbackBenchmarkSum paired fixedWins $selected))
             (bothSolved $both)
             (bothUnanswered (feedbackBenchmarkSum paired bothUnanswered $selected))))
          (commonSolvedMeans
            ((applications
               (metamo (feedbackBenchmarkRatio
                         (feedbackBenchmarkSum paired dynamicApplications $selected) $both))
               (fixedState (feedbackBenchmarkRatio
                             (feedbackBenchmarkSum paired fixedApplications $selected) $both)))
             (estimatedCost
               (metamo (feedbackBenchmarkRatio
                         (feedbackBenchmarkSum paired dynamicCost $selected) $both))
               (fixedState (feedbackBenchmarkRatio
                             (feedbackBenchmarkSum paired fixedCost $selected) $both)))
             (freshProposals
               (metamo (feedbackBenchmarkRatio
                         (feedbackBenchmarkSum paired dynamicProposals $selected) $both))
               (fixedState (feedbackBenchmarkRatio
                             (feedbackBenchmarkSum paired fixedProposals $selected) $both))))))))

(= (feedbackBenchmarkChanged $rows)
   (if (== $rows ())
       ()
       (let (feedbackBenchmarkPair $group $name $order $expected $budget $threshold
                                   $dynamic $fixed)
            (car-atom $rows)
            (if (== $dynamic $fixed)
                (feedbackBenchmarkChanged (cdr-atom $rows))
                (cons-atom (car-atom $rows) (feedbackBenchmarkChanged (cdr-atom $rows)))))))

(= (feedbackBenchmarkReport $rows)
   (let* (($groups (FEEDBACK_BENCHMARK_GROUPS))
          ($budgets (FEEDBACK_BENCHMARK_BUDGETS)))
         ((pairs (length $rows))
          (byBudget
            (collapse
              (let* (($group (superpose $groups))
                     ($budget (superpose $budgets)))
                    (feedbackBenchmarkBudgetSummary $group $budget $rows))))
          (changedCases (feedbackBenchmarkChanged $rows)))))

(= (feedbackBenchmarkSelectionChanges $default $thresholdAware)
   (if (== $default ())
       ()
       (let* (($before (car-atom $default))
              ($after (car-atom $thresholdAware))
              ($rest (feedbackBenchmarkSelectionChanges
                       (cdr-atom $default) (cdr-atom $thresholdAware))))
             (if (== $before $after)
                 $rest
                 (cons-atom (selectionChange $before $after) $rest)))))

(= (feedbackBenchmarkSelectionReport $default $thresholdAware)
   ((default (feedbackBenchmarkReport $default))
    (thresholdAware (feedbackBenchmarkReport $thresholdAware))
    (selectionChanges (feedbackBenchmarkSelectionChanges $default $thresholdAware))))
