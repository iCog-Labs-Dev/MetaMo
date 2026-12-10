(: PlnSearchResult Type)
(: plnSearchResult (-> Expression Symbol Number PlnSearchResult))

;; Stop before matching or materializing another pair.
(= (plnSearchPairs $remaining $seconds $beliefs $attempted $pairLimit $candidateLimit $checked $proposals)
   (if (== $remaining ())
       (plnSearchResult $proposals complete $checked)
       (if (== $seconds ())
           (plnSearchPairs (cdr-atom $remaining) $beliefs $beliefs $attempted
             $pairLimit $candidateLimit $checked $proposals)
           (if (> (+ $checked 1) $pairLimit)
               (plnSearchResult $proposals pairLimit $checked)
               (if (> (+ (length $proposals) 1) $candidateLimit)
                   (plnSearchResult $proposals candidateLimit $checked)
                   (let $fresh
                        (inferenceControlFreshProposals
                          (collapse (plnProposePair (car-atom $remaining) (car-atom $seconds)))
                          $attempted)
                        (plnSearchPairs $remaining (cdr-atom $seconds) $beliefs $attempted
                          $pairLimit $candidateLimit (+ $checked 1)
                          (append $proposals $fresh))))))))

(= (plnSearch $beliefs $attempted $pairLimit $candidateLimit)
   (plnSearchPairs $beliefs $beliefs $beliefs $attempted $pairLimit $candidateLimit 0 ()))

(= (inferenceQueryAntecedents $query $beliefs)
   (collapse
     (let $belief (superpose $beliefs)
          (case $belief
            (((Sentence ((Implication $antecedent $query) $truth) $evidence) $antecedent)
             ($_ (empty)))))))

;; Stable priority tiers; other premises remain searchable.
(= (inferenceSearchPriority (Sentence ($term $truth) $evidence) $query $antecedents)
   (if (== $term $query)
       3
       (case $term
         (((Implication $from $to)
           (if (== $to $query) 3 (if (is-member $to $antecedents) 1 0)))
          ($_ (if (is-member $term $antecedents) 2 0))))))

(= (inferenceSearchOrder $query $beliefs)
   (let $antecedents (inferenceQueryAntecedents $query $beliefs)
        (collapse
          (let* (($priority (superpose (3 2 1 0)))
                 ($belief (superpose $beliefs)))
                (if (== (inferenceSearchPriority $belief $query $antecedents) $priority)
                    $belief
                    (empty))))))
