(: SearchBenchmarkWork Type)
(: searchBenchmarkWork (-> Number Number Number Number SearchBenchmarkWork))

(= (searchBenchmarkDistractors $count)
   (if (<= $count 0)
       ()
       (let* (($fact (atom_concat Noise $count))
              ($result (atom_concat Irrelevant $count))
              ($factId (+ 100 (* 2 $count)))
              ($ruleId (+ 101 (* 2 $count))))
             (append
               ((Sentence ($fact (stv 0.9 0.99)) ($factId))
                (Sentence ((Implication $fact $result) (stv 0.8 0.99))
                          ($ruleId)))
               (searchBenchmarkDistractors (- $count 1))))))

(= (searchBenchmarkRequest $count)
   (inferenceRequest Goal
     (append (searchBenchmarkDistractors $count)
       ((Sentence (Relevant (stv 0.9 0.9)) (1))
        (Sentence ((Implication Relevant Goal) (stv 0.8 0.9)) (2))))
     0))

(= (searchBenchmarkTraceWork $beliefs $attempted $trace)
   (if (== $trace ())
       (searchBenchmarkWork 0 0 0 (length $beliefs))
       (let* (($proposals (inferenceControlFreshProposals
                            (plnPropose $beliefs) $attempted))
              ((inferenceTraceStep $proposal $derived $state) (car-atom $trace))
              ($nextBeliefs (list_to_set (append $beliefs ($derived))))
              ((searchBenchmarkWork $laterPairs $laterProposals
                                    $laterPeak $finalBeliefs)
               (searchBenchmarkTraceWork $nextBeliefs
                 (append $attempted ($proposal)) (cdr-atom $trace))))
             (searchBenchmarkWork
               (+ (* (length $beliefs) (length $beliefs)) $laterPairs)
               (+ (length $proposals) $laterProposals)
               (max (length $proposals) $laterPeak)
               $finalBeliefs))))
