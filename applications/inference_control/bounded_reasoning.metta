(: InferenceSearchWork Type)
(: inferenceSearchWork (-> Number Number Number Number InferenceSearchWork))
(: InferenceBoundedRun Type)
(: inferenceBoundedRun (-> InferenceRun InferenceSearchWork InferenceBoundedRun))

(= (inferenceBoundedFinish $status $steps $request $answer $state $history $work)
   (validationOk
     (inferenceBoundedRun
       (inferenceRun $status $steps $request $answer $state $history) $work)))

(= (inferenceBoundedTransition $state $request $proposals)
   (let $batch
        (inferenceBuildCandidateBatch
          (inferenceAnnotateProposals $proposals
            (inferenceRequestQuery $request) (inferenceRequestBeliefs $request))
          (inferenceRequestNextIndex $request))
        (case (inferenceSelect $state $batch)
          (((validationOk $selection)
            (case (inferenceControlExecute (inferencePreparation $request $batch $selection))
              (((validationOk $execution) (inferenceControlUpdate $state $execution))
               ((validationError $code $details) (validationError $code $details)))))
           ((validationError $code $details) (validationError $code $details))))))

(= (inferenceBoundedRunFrom $state $request $steps $maxSteps $minimumConfidence
      $pairLimit $candidateLimit $history $attempted
      (inferenceSearchWork $checked $generated $peak $truncated))
   (let* (($answer (plnAnswer (inferenceRequestBeliefs $request) (inferenceRequestQuery $request)))
          ($work (inferenceSearchWork $checked $generated $peak $truncated)))
         (if (inferenceAnswerAccepted $answer $minimumConfidence)
             (inferenceBoundedFinish answered $steps $request $answer $state $history $work)
             (if (>= $steps $maxSteps)
                 (inferenceBoundedFinish budgetExhausted $steps $request $answer $state $history $work)
                 (if (>= $checked $pairLimit)
                     (inferenceBoundedFinish generationBudgetExhausted
                       $steps $request $answer $state $history $work)
                     (let* (((plnSearchResult $proposals $searchStatus $checks)
                               (plnSearch
                                 (inferenceSearchOrder (inferenceRequestQuery $request)
                                   (inferenceRequestBeliefs $request))
                                 $attempted (- $pairLimit $checked) $candidateLimit))
                            ($count (length $proposals))
                            ($nextWork (inferenceSearchWork (+ $checked $checks)
                                         (+ $generated $count) (max $peak $count)
                                         (+ $truncated (if (== $searchStatus complete) 0 1)))))
                           (if (== $proposals ())
                               (inferenceBoundedFinish
                                 (if (== $searchStatus complete) noCandidates generationBudgetExhausted)
                                 $steps $request $answer $state $history $nextWork)
                               (case (inferenceBoundedTransition $state $request $proposals)
                                 (((validationOk $outcome)
                                   (inferenceBoundedRunFrom
                                     (inferenceOutcomeState $outcome) (inferenceOutcomeNextRequest $outcome)
                                     (+ $steps 1) $maxSteps $minimumConfidence $pairLimit $candidateLimit
                                     (append $history ($outcome))
                                     (append $attempted
                                       ((inferenceExecutionProposal (inferenceOutcomeExecution $outcome))))
                                     $nextWork))
                                  ((validationError $code $details) (validationError $code $details)))))))))))

;; Pair budget is global; candidate budget is per selection step.
(= (inferenceSearchValidBudget $value $minimum)
   (let $rounded (roundNum $value 0)
        (and (>= $value $minimum) (and (<= $value $rounded) (>= $value $rounded)))))

(= (inferenceControlRunBounded $state $request $maxSteps $minimumConfidence $pairLimit $candidateLimit)
   (if (not (inferenceSearchValidBudget $maxSteps 0))
       (validationError invalid-step-budget $maxSteps)
       (if (not (inferenceValidMinimumConfidence $minimumConfidence))
           (validationError invalid-minimum-confidence $minimumConfidence)
           (if (not (inferenceSearchValidBudget $pairLimit 0))
               (validationError invalid-pair-budget $pairLimit)
               (if (not (inferenceSearchValidBudget $candidateLimit 1))
                   (validationError invalid-candidate-budget $candidateLimit)
                   (inferenceBoundedRunFrom $state $request 0 $maxSteps $minimumConfidence
                     $pairLimit $candidateLimit () () (inferenceSearchWork 0 0 0 0)))))))
