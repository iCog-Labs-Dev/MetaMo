(: InferenceAnnotatedProposal Type)
(: inferenceAnnotatedProposal
   (-> PlnProposal Expression Expression Expression InferenceAnnotatedProposal))

(= (inferencePredictedTerm
      (plnProposal deduction
        (Sentence ((Implication $a $b) $t1) $e1)
        (Sentence ((Implication $b $c) $t2) $e2)))
   (Implication $a $c))

(= (inferencePredictedTerm
      (plnProposal deduction
        (Sentence ((Inheritance $a $b) $t1) $e1)
        (Sentence ((Inheritance $b $c) $t2) $e2)))
   (Inheritance $a $c))

(= (inferencePredictedTerm
      (plnProposal induction
        (Sentence ((Implication $a $b) $t1) $e1)
        (Sentence ((Implication $a $c) $t2) $e2)))
   (Implication $b $c))

(= (inferencePredictedTerm
      (plnProposal induction
        (Sentence ((Inheritance $a $b) $t1) $e1)
        (Sentence ((Inheritance $a $c) $t2) $e2)))
   (Inheritance $b $c))

(= (inferencePredictedTerm
      (plnProposal abduction
        (Sentence ((Implication $a $c) $t1) $e1)
        (Sentence ((Implication $b $c) $t2) $e2)))
   (Implication $a $b))

(= (inferencePredictedTerm
      (plnProposal abduction
        (Sentence ((Inheritance $a $c) $t1) $e1)
        (Sentence ((Inheritance $b $c) $t2) $e2)))
   (Inheritance $a $b))

(= (inferencePredictedTerm
      (plnProposal modus-ponens
        (Sentence ($a $t1) $e1)
        (Sentence ((Implication $a $b) $t2) $e2)))
   $b)

(= (inferencePredictedTerm
      (plnProposal revision
        (Sentence ($term $t1) $e1)
        (Sentence ($term $t2) $e2)))
   $term)

(= (inferenceIsBridge $predicted $query $belief)
   (case ($predicted $query $belief)
     (
       (((Implication $a $mid) (Implication $a $goal)
         (Sentence ((Implication $mid $goal) $truth) $evidence)) True)
       (((Inheritance $a $mid) (Inheritance $a $goal)
         (Sentence ((Inheritance $mid $goal) $truth) $evidence)) True)
       (($mid $goal
         (Sentence ((Implication $mid $goal) $truth) $evidence)) True)
       ($_ False))))

(= (inferenceBridgeBeliefs $predicted $query $beliefs)
   (collapse
     (let $belief (superpose $beliefs)
          (if (inferenceIsBridge $predicted $query $belief)
              $belief
              (empty)))))

(= (inferenceBridgePriority (Sentence ($term (stv $strength $confidence)) $evidence))
   $confidence)
(= (inferenceBridgePriority ()) -1.0)

(= (inferenceBestBridgeFrom $best $items)
   (if (== $items ())
       $best
       (let* (($head (car-atom $items))
              ($tail (cdr-atom $items)))
             (if (> (inferenceBridgePriority $head) (inferenceBridgePriority $best))
                 (inferenceBestBridgeFrom $head $tail)
                 (inferenceBestBridgeFrom $best $tail)))))

(= (inferenceBestBridge $predicted $query $beliefs)
   (inferenceBestBridgeFrom () (inferenceBridgeBeliefs $predicted $query $beliefs)))

(= (inferenceProposalContext
      (plnProposal $rule $first $second) $query $beliefs)
   (let* (($predicted (inferencePredictedTerm (plnProposal $rule $first $second)))
          ($bridge (inferenceBestBridge $predicted $query $beliefs)))
         (if (== $bridge ())
             ($first $second)
             (list_to_set (append ($first $second) ($bridge))))))

(= (inferenceQueryRelevance $predicted $query $bridge)
   (if (== $predicted $query)
       1.0
       (if (== $bridge ()) 0.0 0.75)))

(= (inferenceTermPresent $term $beliefs)
   (> (length
        (collapse
          (let (Sentence ($existing $truth) $evidence) (superpose $beliefs)
               (if (== $term $existing) True (empty)))))
      0))

(= (inferenceNovelty $term $beliefs)
   (if (inferenceTermPresent $term $beliefs) 0.0 1.0))

(= (inferencePremiseConfidence
      (plnProposal $rule
        (Sentence ($term1 (stv $strength1 $confidence1)) $evidence1)
        (Sentence ($term2 (stv $strength2 $confidence2)) $evidence2)))
   (min $confidence1 $confidence2))

(= (inferenceLinkConfidence $rule $a $b $c
      (stv $firstStrength $firstConfidence)
      (stv $secondStrength $secondConfidence))
   (case ((collapse (plnTermStv $a))
          (collapse (plnTermStv $b))
          (collapse (plnTermStv $c)))
     (((((stv $as $ac)) ((stv $bs $bc)) ((stv $cs $cc)))
       (if (case $rule
             ((deduction
               (and (plnConditionalConsistent $as $bs $firstStrength)
                    (plnConditionalConsistent $bs $cs $secondStrength)))
              (induction
               (if (<= $bs 0.0)
                   False
                   (and (plnConditionalConsistent $as $bs $firstStrength)
                        (and (plnConditionalConsistent $as $cs $secondStrength)
                             (plnConditionalConsistent $bs $as
                               (/ (* $firstStrength $as) $bs))))))
              (abduction
               (if (<= $cs 0.0)
                   False
                   (and (plnConditionalConsistent $as $cs $firstStrength)
                        (and (plnConditionalConsistent $bs $cs $secondStrength)
                             (plnConditionalConsistent $cs $bs
                               (/ (* $secondStrength $bs) $cs))))))))
           (min $ac (min $bc (min $cc
             (min $firstConfidence $secondConfidence))))
           0.0))
      ($_ 0.0))))

(= (inferenceEstimatedConclusionConfidence
      (plnProposal deduction
        (Sentence (($relation $a $b) $first) $e1)
        (Sentence (($relation $b $c) $second) $e2)))
   (inferenceLinkConfidence deduction $a $b $c $first $second))
(= (inferenceEstimatedConclusionConfidence
      (plnProposal induction
        (Sentence (($relation $a $b) $first) $e1)
        (Sentence (($relation $a $c) $second) $e2)))
   (inferenceLinkConfidence induction $a $b $c $first $second))
(= (inferenceEstimatedConclusionConfidence
      (plnProposal abduction
        (Sentence (($relation $a $c) $first) $e1)
        (Sentence (($relation $b $c) $second) $e2)))
   (inferenceLinkConfidence abduction $a $b $c $first $second))
(= (inferenceEstimatedConclusionConfidence
      (plnProposal modus-ponens
        (Sentence ($term (stv $s1 $c1)) $e1)
        (Sentence ((Implication $term $goal) (stv $s2 $c2)) $e2)))
   (* $c1 $c2))
(= (inferenceEstimatedConclusionConfidence
      (plnProposal revision
        (Sentence ($term (stv $s1 $c1)) $e1)
        (Sentence ($term (stv $s2 $c2)) $e2)))
   (if (>= $c1 1.0)
       $c1
       (if (>= $c2 1.0)
           $c2
           (let* (($w1 (/ $c1 (- 1.0 $c1)))
                  ($w2 (/ $c2 (- 1.0 $c2)))
                  ($w (+ $w1 $w2)))
                 (if (<= $w 0.0) 0.0 (/ $w (+ $w 1.0)))))))

(= (inferenceEstimatedCost (plnProposal $type $first $second))
   (case $type (
     (deduction 0.5)
     (induction 0.75)
     (abduction 0.75)
     (modus-ponens 0.25)
     (revision 0.25)
     ($_ 1.0))))

(= (inferenceProposalFeatures $proposal $query $beliefs)
   (let* (($predicted (inferencePredictedTerm $proposal))
          ($bridge (inferenceBestBridge $predicted $query $beliefs))
          ($confidence (inferencePremiseConfidence $proposal)))
         (stimulusFeatures
           ((query_relevance (inferenceQueryRelevance $predicted $query $bridge))
            (novelty (inferenceNovelty $predicted $beliefs))
            (premise_confidence $confidence)
            (estimated_cost (inferenceEstimatedCost $proposal))
            (estimated_risk (- 1.0 $confidence))))))

(= (inferenceAnnotateProposal $proposal $query $beliefs)
   (inferenceAnnotatedProposal
     $proposal
     (inferencePredictedTerm $proposal)
     (inferenceProposalContext $proposal $query $beliefs)
     (inferenceProposalFeatures $proposal $query $beliefs)))

(= (inferenceAnnotateProposals $proposals $query $beliefs)
   (collapse
     (let $proposal (superpose $proposals)
          (inferenceAnnotateProposal $proposal $query $beliefs))))

(= (inferenceAnnotationField
      (inferenceAnnotatedProposal $proposal $term $context $features) $field)
   (case $field
     ((proposal $proposal)
      (term $term)
      (context $context)
      (features $features)
      ($_ (empty)))))

(= (inferenceAnnotationProposal $record) (inferenceAnnotationField $record proposal))
(= (inferenceAnnotationTerm $record) (inferenceAnnotationField $record term))
(= (inferenceAnnotationContext $record) (inferenceAnnotationField $record context))
(= (inferenceAnnotationFeatures $record) (inferenceAnnotationField $record features))
