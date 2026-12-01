(: InferenceScenario Type)
(: inferenceScenario (-> Symbol InferenceRequest Number InferenceScenario))

(= (plnTermStv LowA) (stv 0.2 0.9))
(= (plnTermStv LowB) (stv 0.3 0.4))
(= (plnTermStv LowC) (stv 0.5 0.9))
(= (plnTermStv HighB) (stv 0.4 0.9))

(= (INFERENCE_EVALUATION_SCENARIOS)
   (competingPaths irrelevantBeliefs uncertainPremises revision unreachable
    deductionChain overlappingEvidence initialAnswer induction abduction
    mixedRules feedbackTradeoff confidenceThreshold lowPriorPaths
    missingPriorDistractor revisionThreshold confidenceStrengthTradeoff
    revisionCompetition))


(= (inferenceEvaluationScenario $name)
   (case $name
     ((competingPaths
       (inferenceScenario competingPaths
         (inferenceRequest Goal
           ((Sentence (Weak (stv 0.9 0.4)) (1))
            (Sentence ((Implication Weak Goal) (stv 0.8 0.4)) (2))
            (Sentence (Strong (stv 0.9 0.9)) (3))
            (Sentence ((Implication Strong Goal) (stv 0.8 0.9)) (4))) 0) 1))
      (irrelevantBeliefs
       (inferenceScenario irrelevantBeliefs
         (inferenceRequest Goal
           ((Sentence (Distractor (stv 0.9 0.99)) (11))
            (Sentence ((Implication Distractor Noise) (stv 0.8 0.99)) (12))
            (Sentence (Relevant (stv 0.9 0.8)) (13))
            (Sentence ((Implication Relevant Goal) (stv 0.8 0.8)) (14))) 0) 1))
      (uncertainPremises
       (inferenceScenario uncertainPremises
         (inferenceRequest Goal
           ((Sentence (Uncertain (stv 0.9 0.2)) (21))
            (Sentence ((Implication Uncertain Goal) (stv 0.8 0.3)) (22))) 0) 1))
      (revision
       (inferenceScenario revision
         (inferenceRequest Missing
           ((Sentence (Evidence (stv 0.6 0.5)) (31))
            (Sentence (Evidence (stv 0.6 0.5)) (32))) 0) 1))
      (unreachable
       (inferenceScenario unreachable
         (inferenceRequest Missing
           ((Sentence (Start (stv 0.9 0.8)) (41))
            (Sentence ((Implication Start Other) (stv 0.8 0.8)) (42))) 0) 3))
      (deductionChain
       (inferenceScenario deductionChain
         (inferenceRequest (Inheritance EvalA EvalD)
           ((Sentence ((Inheritance EvalA EvalB) (stv 0.8 0.9)) (51))
            (Sentence ((Inheritance EvalB EvalC) (stv 0.7 0.8)) (52))
            (Sentence ((Inheritance EvalC EvalD) (stv 0.6 0.9)) (53))) 0) 2))
      (overlappingEvidence
       (inferenceScenario overlappingEvidence
         (inferenceRequest Goal
           ((Sentence (Shared (stv 0.9 0.8)) (61))
            (Sentence ((Implication Shared Goal) (stv 0.8 0.8)) (61))) 0) 3))
      (induction
       (inferenceScenario induction
         (inferenceRequest (Inheritance EvalB EvalC)
           ((Sentence ((Inheritance EvalA EvalB) (stv 0.8 0.9)) (81))
            (Sentence ((Inheritance EvalA EvalC) (stv 0.7 0.8)) (82))) 0) 1))
      (abduction
       (inferenceScenario abduction
         (inferenceRequest (Inheritance EvalA EvalB)
           ((Sentence ((Inheritance EvalA EvalC) (stv 0.8 0.9)) (91))
            (Sentence ((Inheritance EvalB EvalC) (stv 0.7 0.8)) (92))) 0) 1))
      (mixedRules
       (inferenceScenario mixedRules
         (inferenceRequest (Inheritance EvalB EvalD)
           ((Sentence ((Inheritance EvalA EvalB) (stv 0.8 0.9)) (101))
            (Sentence ((Inheritance EvalA EvalC) (stv 0.7 0.8)) (102))
            (Sentence ((Inheritance EvalD EvalB) (stv 0.7 0.9)) (103))
            (Sentence ((Inheritance EvalC EvalD) (stv 0.6 0.9)) (104))
            (Sentence (Distractor (stv 0.9 0.99)) (105))
            (Sentence ((Implication Distractor Noise) (stv 0.8 0.99)) (106))) 0) 2))
      (feedbackTradeoff
       (inferenceScenario feedbackTradeoff
         (inferenceRequest (Inheritance EvalB EvalD)
           ((Sentence ((Inheritance EvalA EvalB) (stv 0.8 0.9)) (111))
            (Sentence ((Inheritance EvalA EvalC) (stv 0.7 0.8)) (112))
            (Sentence ((Inheritance EvalC EvalD) (stv 0.6 0.65)) (113))
            (Sentence ((Inheritance EvalD EvalC) (stv 0.7 0.9)) (114))
            (Sentence (Distractor (stv 0.9 0.99)) (115))
            (Sentence ((Implication Distractor Noise) (stv 0.8 0.99)) (116))) 0) 2))
      (confidenceThreshold
       (inferenceScenario confidenceThreshold
         (inferenceRequest Goal
           ((Sentence (Weak (stv 0.9 0.8)) (121))
            (Sentence ((Implication Weak Goal) (stv 0.8 0.8)) (122))
            (Sentence (Strong (stv 0.9 0.9)) (123))
            (Sentence ((Implication Strong Goal) (stv 0.8 0.8)) (124))) 0) 1))
      (lowPriorPaths
       (inferenceScenario lowPriorPaths
         (inferenceRequest (Inheritance LowA LowC)
           ((Sentence ((Inheritance LowA LowB) (stv 0.8 0.8)) (131))
            (Sentence ((Inheritance LowB LowC) (stv 0.7 0.8)) (132))
            (Sentence ((Inheritance LowA HighB) (stv 0.8 0.8)) (133))
            (Sentence ((Inheritance HighB LowC) (stv 0.7 0.8)) (134))) 0) 1))
      (missingPriorDistractor
       (inferenceScenario missingPriorDistractor
         (inferenceRequest Goal
           ((Sentence ((Inheritance UnknownA UnknownB) (stv 0.8 0.9)) (141))
            (Sentence ((Inheritance UnknownB UnknownC) (stv 0.7 0.9)) (142))
            (Sentence (Direct (stv 0.9 0.9)) (143))
            (Sentence ((Implication Direct Goal) (stv 0.8 0.9)) (144))) 0) 1))
      (revisionThreshold
       (inferenceScenario revisionThreshold
         (inferenceRequest Evidence
           ((Sentence (Evidence (stv 0.6 0.5)) (151))
            (Sentence (Evidence (stv 0.6 0.5)) (152))) 0) 1))
      (confidenceStrengthTradeoff
       (inferenceScenario confidenceStrengthTradeoff
         (inferenceRequest Goal
           ((Sentence (Plausible (stv 0.9 0.8)) (161))
            (Sentence ((Implication Plausible Goal) (stv 0.9 0.8)) (162))
            (Sentence (Refuted (stv 0.2 0.9)) (163))
            (Sentence ((Implication Refuted Goal) (stv 0.2 0.8)) (164))) 0) 1))
      (revisionCompetition
       (inferenceScenario revisionCompetition
         (inferenceRequest Evidence
           ((Sentence (Source (stv 0.9 0.8)) (171))
            (Sentence ((Implication Source Evidence) (stv 0.8 0.8)) (172))
            (Sentence (Evidence (stv 0.6 0.55)) (173))
            (Sentence (Evidence (stv 0.6 0.55)) (174))) 0) 1))
      (initialAnswer
       (inferenceScenario initialAnswer
         (inferenceRequest Goal ((Sentence (Goal (stv 0.7 0.6)) (71))) 0) 0)))))

(= (inferenceEvaluateScenario $policy
      (inferenceScenario $name $request $budget))
   (case $policy
     ((metamo (inferenceEvaluateControlled (inferenceControlDefaultState) $request $budget))
      (fixedState (inferenceEvaluateFixedState (inferenceControlDefaultState) $request $budget))
      (thresholdAware (inferenceEvaluateThresholdAware
                        (inferenceControlDefaultState) $request $budget))
      (premiseProxy (inferenceEvaluatePremiseProxy
                      (inferenceControlDefaultState) $request $budget
                      (INFERENCE_CONTROL_MIN_CONFIDENCE)))
      (confidenceFirst (inferenceEvaluateConfidence $request $budget))
      (queryRelevance (inferenceEvaluateRelevance $request $budget)))))
