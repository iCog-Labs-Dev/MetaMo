;; Host verification of model-generated frame relations.
;;
;; The check compares observable facts of the two frames using the declared
;; RelationCheckRule rows in registry.metta. It never trusts a model answer,
;; never merges, rewrites or switches frames, and records nothing by itself.
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/host_relations.pl)
   (relationCreatedBefore))

;; The facts a check may compare, read from one Frame record.
(: FrameFactsType Type)
(: FrameFacts (-> Atom Atom Atom Atom FrameFactsType))

;; The outcome of one check and the facts that decided it.
(: RelationCheckType Type)
(: RelationCheck (-> Symbol Atom RelationCheckType))

;; Every frame the host knows: the current frame cache, then active and
;; completed frames.
;; Example: (size-atom (hostRelationKnownFrames)) -> number of known frames + 1
(= (hostRelationKnownFrames)
    (cons-atom (cfv2-current-frame)
        (append (get-state &cfv2-active-framespace) (get-state &cfv2-completed-framespace)))
)

;; The frame with this ID, or None.
;; Example: (hostRelationFrame "unknown-frame") -> None
(= (hostRelationFrame $id)
    (let $matches (filter-atom (hostRelationKnownFrames) $frame
                     (== (cfv2-check-frame-id $frame $id) True))
        (if (== $matches ())
            None
            (car-atom $matches)
        )
    )
)

;; The comparable facts of a Frame record.
;; Example: (hostRelationFacts frame) -> (FrameFacts id parent deliverables created-at)
(= (hostRelationFacts $frame)
    (case $frame
        (
            (
                (Frame (frameID $id) (parent-frameID $parent) $_ $_ $_ $_ $_ $_ $_ $_ $_ $_ $_
                    (deliverables $deliverables) $_ $_ (created-at $created) $_ $_ $_)
                (FrameFacts $id $parent $deliverables $created)
            )
            ($_ None)
        )
    )
)

;; One frame is the other's parent: parent and subgoal are not duplicates.
;; Example: (hostRelationFact parent-child (FrameFacts "a" "b" () "") (FrameFacts "b" () () "")) -> True
(= (hostRelationFact parent-child (FrameFacts $a $parentA $_ $_) (FrameFacts $b $parentB $_ $_))
    (or (== $parentA $b) (== $parentB $a))
)

;; Both frames have the same, nonempty deliverables.
;; Example: (hostRelationFact same-deliverables (FrameFacts "a" () ("x") "") (FrameFacts "b" () ("x") "")) -> True
(= (hostRelationFact same-deliverables (FrameFacts $_ $_ $deliverablesA $_) (FrameFacts $_ $_ $deliverablesB $_))
    (and (!= $deliverablesA ()) (== $deliverablesA $deliverablesB))
)

;; The source frame's parent is the target frame.
;; Example: (hostRelationFact source-parent-is-target (FrameFacts "a" "b" () "") (FrameFacts "b" () () "")) -> True
(= (hostRelationFact source-parent-is-target (FrameFacts $_ $parentA $_ $_) (FrameFacts $b $_ $_ $_))
    (== $parentA $b)
)

;; The source frame was created before the target frame, so it cannot continue
;; or supersede it.
;; Example: created "2026-12-01 10:00:00" before "2026-12-02 09:00:00" -> True
(= (hostRelationFact source-predates-target (FrameFacts $_ $_ $_ $createdA) (FrameFacts $_ $_ $_ $createdB))
    (relationCreatedBefore $createdA $createdB)
)

;; The declared facts for this relation type and outcome that hold.
;; Example: (hostRelationMatches DuplicateOf Refuted factsA factsB) -> (parent-child)
(= (hostRelationMatches $type $outcome $factsA $factsB)
    (let $facts (collapse (match &self (RelationCheckRule $type $outcome $fact) $fact))
        (filter-atom $facts $fact (hostRelationFact $fact $factsA $factsB))
    )
)

;; Refuting facts win; then confirming facts; otherwise the check is Unresolved.
;; Example: (hostRelationJudge DuplicateOf factsA factsB) -> (RelationCheck Refuted (parent-child))
(= (hostRelationJudge $type $factsA $factsB)
    (let*
        (
            ($refuting (hostRelationMatches $type Refuted $factsA $factsB))
            ($confirming (hostRelationMatches $type Confirmed $factsA $factsB))
        )
        (case ($refuting $confirming)
            (
                ((() ()) (RelationCheck Unresolved ()))
                ((() $_) (RelationCheck Confirmed $confirming))
                ($_ (RelationCheck Refuted $refuting))
            )
        )
    )
)

;; Check one relation against the known frames. A missing frame is Unresolved.
;; Example: (hostRelationCheck "frame-a" "frame-b" DuplicateOf) -> (RelationCheck Confirmed (same-deliverables))
(= (hostRelationCheck $a $b $type)
    (let*
        (
            ($factsA (hostRelationFacts (hostRelationFrame $a)))
            ($factsB (hostRelationFacts (hostRelationFrame $b)))
        )
        (case ($factsA $factsB)
            (
                ((None $_) (RelationCheck Unresolved (missing-frame)))
                (($_ None) (RelationCheck Unresolved (missing-frame)))
                ($_ (hostRelationJudge $type $factsA $factsB))
            )
        )
    )
)
