(= (ANSWER_VALIDATION_CASES)
   (chainPositive chainNegative distractedPositive distractedNegative
    conflictPositive conflictNegative revisionPositive revisionNegative
    weakPositive weakNegative))
(= (ANSWER_VALIDATION_BUDGETS) (1 3 5))
(= (ANSWER_VALIDATION_CONFIDENCES) (0.7 0.85))
(= (ANSWER_VALIDATION_POLICIES)
   (defaultDynamic defaultFixed thresholdDynamic thresholdFixed confidenceFirst queryRelevance))

(= (answerValidationChain $strength)
   ((Sentence (RecordedV (stv 0.98 0.95)) (301))
    (Sentence ((Implication RecordedV VerifiedV) (stv 0.95 0.95)) (302))
    (Sentence ((Implication VerifiedV AuthorizedV) (stv 0.95 0.95)) (303))
    (Sentence ((Implication AuthorizedV AccessV) (stv $strength 0.95)) (304))))

(= (answerValidationDistractors)
   ((Sentence (SensorV (stv 0.99 0.99)) (311))
    (Sentence ((Implication SensorV SignalV) (stv 0.99 0.99)) (312))
    (Sentence (CacheV (stv 0.99 0.99)) (313))
    (Sentence ((Implication CacheV ReadyV) (stv 0.99 0.99)) (314))))

(= (answerValidationConflict $validStrength $corruptStrength)
   ((Sentence (RecordV (stv 0.98 0.75)) (321))
    (Sentence ((Implication RecordV AccessV) (stv $validStrength 0.85)) (322))
    (Sentence (CorruptV (stv 0.99 0.95)) (323))
    (Sentence ((Implication CorruptV AccessV) (stv $corruptStrength 0.95)) (324))))

(= (answerValidationRevision $first $second)
   ((Sentence (AccessV (stv $first 0.6)) (331))
    (Sentence (AccessV (stv $second 0.6)) (332))))

(= (answerValidationWeak $strength)
   ((Sentence (RecordV (stv 0.98 0.4)) (341))
    (Sentence ((Implication RecordV AccessV) (stv $strength 0.6)) (342))))

;; Expected directions describe the simulated world, not the predicted conclusion.
(= (answerValidationFixture $name)
   (case $name
     ((chainPositive (positive (answerValidationChain 0.95)))
      (chainNegative (negative (answerValidationChain 0.04)))
      (distractedPositive
        (positive (append (answerValidationDistractors) (answerValidationChain 0.95))))
      (distractedNegative
        (negative (append (answerValidationDistractors) (answerValidationChain 0.04))))
      (conflictPositive (positive (answerValidationConflict 0.95 0.04)))
      (conflictNegative (negative (answerValidationConflict 0.04 0.95)))
      (revisionPositive (positive (answerValidationRevision 0.85 0.75)))
      (revisionNegative (negative (answerValidationRevision 0.15 0.25)))
      (weakPositive (positive (answerValidationWeak 0.95)))
      (weakNegative (negative (answerValidationWeak 0.04))))))
