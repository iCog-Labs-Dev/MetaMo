(= (SCALING_CASES) ((distractors 0) (distractors 8) (distractors 32)
                      (branching 2) (branching 4) (branching 8)))
(= (SCALING_BUDGET) 3)
(= (SCALING_CONFIDENCE) 0.7)
(= (SCALING_POLICIES)
   (defaultDynamic defaultFixed thresholdDynamic thresholdFixed confidenceFirst queryRelevance))
(= (SCALING_ORDERS) (original reversed))

(= (scalingBranches $count)
   (if (<= $count 0)
       ()
       (cons-atom
         (Sentence ((Implication ScaleRoot (ScaleBranch $count)) (stv 0.8 0.95))
                   ((+ 500 $count)))
         (scalingBranches (- $count 1)))))

(= (scalingRequest distractors $size) (searchBenchmarkRequest $size))
(= (scalingRequest branching $size)
   (inferenceRequest Goal
     (append
       ((Sentence (ScaleRoot (stv 0.9 0.95)) (401)))
       (append (scalingBranches $size)
         ((Sentence ((Implication (ScaleBranch 1) Goal) (stv 0.8 0.95)) (402)))))
     0))

(= (scalingEvaluate $policy $request)
   (answerValidationEvaluate $policy $request (SCALING_BUDGET) (SCALING_CONFIDENCE)))

(= (scalingResultFrom
      (validationOk (inferenceEvaluation $policy $status $answer $applications $cost $trace)))
   (scalingResult $status
     (case $answer
       ((((stv $strength $confidence) $evidence)
         (inferenceQualityClass $status $strength positive))
        (() unanswered)))
     $applications $cost $answer))
(= (scalingResultFrom (validationError $code $details))
   (scalingError $code $details))

(= (scalingBenchmarkRun $policy $family $size $order)
   (scalingResultFrom
     (scalingEvaluate $policy
       (inferenceQualityRequest $order (scalingRequest $family $size)))))

(= (scalingProfileResult $policy $family $size $order $request
      (validationOk (inferenceEvaluation $name $status $answer $applications $cost $trace)))
   (let (searchBenchmarkWork $pairChecks $proposals $peak $finalBeliefs)
        (searchBenchmarkTraceWork (inferenceRequestBeliefs $request) () $trace)
        (scalingProfile $family $size $order $policy
          (length (inferenceRequestBeliefs $request))
          (scalingResultFrom
            (validationOk (inferenceEvaluation $name $status $answer $applications $cost $trace)))
          $pairChecks $proposals $peak $finalBeliefs)))
(= (scalingProfileResult $policy $family $size $order $request
      (validationError $code $details))
   (scalingProfileError $family $size $order $policy $code $details))

(= (scalingBenchmarkProfile $policy $family $size $order)
   (let $request (inferenceQualityRequest $order (scalingRequest $family $size))
        (scalingProfileResult $policy $family $size $order $request
          (scalingEvaluate $policy $request))))

(= (scalingBenchmarkGrid)
   (let* (($cases (SCALING_CASES)) ($orders (SCALING_ORDERS)) ($policies (SCALING_POLICIES)))
         (collapse
           (let* ((($family $size) (superpose $cases))
                  ($order (superpose $orders)) ($policy (superpose $policies)))
                 (scalingBenchmarkProfile $policy $family $size $order)))))

(= (scalingBenchmarkReport $rows)
   ((settings (length $rows)) (budget (SCALING_BUDGET))
    (minimumConfidence (SCALING_CONFIDENCE)) (results $rows)))
