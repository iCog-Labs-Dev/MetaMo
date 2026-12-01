!(import! &self ../pln)
!(import! &self ../stimulus)

(= (plnTermStv PriorA) (stv 0.2 0.9))
(= (plnTermStv PriorB) (stv 0.3 0.4))
(= (plnTermStv PriorC) (stv 0.4 0.8))
(= (plnTermStv InvalidA) (stv 0.8 0.9))
(= (plnTermStv InvalidB) (stv 0.2 0.9))
(= (plnTermStv InvalidC) (stv 0.1 0.9))
(= (plnTermStv ZeroB) (stv 0.0 0.9))
(= (plnTermStv ZeroC) (stv 0.0 0.9))

!(test (inferenceEstimatedConclusionConfidence
         (plnProposal modus-ponens
           (Sentence (Start (stv 0.9 0.8)) (1))
           (Sentence ((Implication Start Goal) (stv 0.8 0.8)) (2))))
       0.6400000000000001)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal deduction
           (Sentence ((Inheritance PriorA PriorB) (stv 0.8 0.9)) (3))
           (Sentence ((Inheritance PriorB PriorC) (stv 0.7 0.8)) (4))))
       0.4)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal induction
           (Sentence ((Inheritance PriorA PriorB) (stv 0.8 0.9)) (3))
           (Sentence ((Inheritance PriorA PriorC) (stv 0.7 0.8)) (4))))
       (plnTruthConfidence
         (plnTruthInduction
           (plnTermStv PriorA) (plnTermStv PriorB) (plnTermStv PriorC)
           (stv 0.8 0.9) (stv 0.7 0.8))))
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal abduction
           (Sentence ((Inheritance PriorA PriorC) (stv 0.8 0.9)) (3))
           (Sentence ((Inheritance PriorB PriorC) (stv 0.7 0.8)) (4))))
       (plnTruthConfidence
         (plnTruthAbduction
           (plnTermStv PriorA) (plnTermStv PriorB) (plnTermStv PriorC)
           (stv 0.8 0.9) (stv 0.7 0.8))))
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal revision
           (Sentence (Evidence (stv 0.6 0.5)) (5))
           (Sentence (Evidence (stv 0.7 0.5)) (6))))
       0.6666666666666666)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal induction
           (Sentence ((Implication Unknown Weak) (stv 0.8 0.9)) (7))
           (Sentence ((Implication Unknown Strong) (stv 0.7 0.8)) (8))))
       0.0)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal deduction
           (Sentence ((Inheritance InvalidA InvalidB) (stv 0.8 0.9)) (9))
           (Sentence ((Inheritance InvalidB InvalidC) (stv 0.1 0.8)) (10))))
       0.0)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal revision
           (Sentence (Evidence (stv 0.6 1.0)) (11))
           (Sentence (Evidence (stv 0.7 0.5)) (12))))
       1.0)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal induction
           (Sentence ((Inheritance PriorA ZeroB) (stv 0.0 0.9)) (13))
           (Sentence ((Inheritance PriorA PriorC) (stv 0.7 0.8)) (14))))
       0.0)
!(test (inferenceEstimatedConclusionConfidence
         (plnProposal abduction
           (Sentence ((Inheritance PriorA ZeroC) (stv 0.0 0.9)) (15))
           (Sentence ((Inheritance PriorB ZeroC) (stv 0.0 0.8)) (16))))
       0.0)
