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

;; The outcome of one verify-relation command.
(: RelationVerifiedType Type)
(: RelationVerified (-> Atom Atom Symbol Symbol Atom RelationVerifiedType))
(: RelationVerificationSkipped (-> Symbol RelationVerifiedType))

;; True for a stored relation of a verified type that has no evidence yet.
;; Example: an Unverified DuplicateOf relation -> True
(= (hostRelationPending $relation)
    (case $relation
        (
            (
                (Relation (FrameID-1 $a) (FrameID-2 $b) (Class $type) $_ $_)
                (and (relationTypeVerified $type)
                     (== (cfv2-relation-evidence-status $a $b $type) Unverified))
            )
            ($_ False)
        )
    )
)

;; The first pending relation of the current frame, or None.
;; Example: (hostPendingRelation) -> (Relation (FrameID-1 "a") (FrameID-2 "b") (Class DuplicateOf) ...)
(= (hostPendingRelation)
    (let $pending (filter-atom (cfv2-get-relation (get-state &cfv2-current-frame-id)) $relation
                     (hostRelationPending $relation))
        (if (== $pending ())
            None
            (car-atom $pending)
        )
    )
)

;; One pending or asked user question about one relation at one evidence revision.
(: RelationQuestionType Type)
(: RelationQuestion (-> Atom Atom Symbol Number Symbol RelationQuestionType))
(: NoRelationQuestion RelationQuestionType)

!(bind! &relation-question (new-state NoRelationQuestion))

;; An Unresolved host check leaves one question for the user; decisive results
;; leave none. The question is tied to the evidence revision it was raised at.
;; Example: (hostRememberRelationQuestion "a" "b" DuplicateOf Unresolved 1) -> Pending question
(= (hostRememberRelationQuestion $a $b $type $status $revision)
    (if (== $status Unresolved)
        (change-state! &relation-question (RelationQuestion $a $b $type $revision Pending))
        True
    )
)

;; Check one relation and record the result as host-check evidence at the
;; revision the check saw, so a concurrent or repeated delivery is rejected.
;; Example: (hostVerifyRelation relation) -> (RelationVerified "a" "b" DuplicateOf Refuted (parent-child))
(= (hostVerifyRelation (Relation (FrameID-1 $a) (FrameID-2 $b) (Class $type) $_ $_))
    (let*
        (
            ($revision (cfv2-relation-evidence-revision $a $b $type))
            ((RelationCheck $status $basis) (hostRelationCheck $a $b $type))
            ($recorded (cfv2-record-relation-evidence $a $b $type $revision $status host-check $basis))
        )
        (case $recorded
            (
                (
                    (RelationEvidenceRecorded $_ $_ $_ $_ $next)
                    (progn
                        (hostRememberRelationQuestion $a $b $type $status $next)
                        (RelationVerified $a $b $type $status $basis)
                    )
                )
                ((RelationEvidenceRejected $reason) (RelationVerificationSkipped $reason))
            )
        )
    )
)

;; Handler for the host command (verify-relation), run through normal dispatch.
;; It checks the current frame's first pending relation and never merges,
;; rewrites or switches frames.
;; Example: with nothing pending -> (RelationVerificationSkipped NoPendingRelation)
(= (verify-relation)
    (case (hostPendingRelation)
        (
            (None (RelationVerificationSkipped NoPendingRelation))
            ($relation (hostVerifyRelation $relation))
        )
    )
)

;; ---------------------------------------------------------------------------
;; User fallback for Unresolved relations
;; ---------------------------------------------------------------------------

;; A short description of a frame for the user question: its first deliverable,
;; or its ID when it has none.
;; Example: (hostRelationSummary "frame-a") -> "Summarize the report"
(= (hostRelationSummary $id)
    (case (hostRelationFacts (hostRelationFrame $id))
        (
            ((FrameFacts $_ $_ $deliverables $_) (hostRelationFirstText $deliverables $id))
            ($_ $id)
        )
    )
)

;; The first item of a nonempty list, or the fallback.
;; Example: (hostRelationFirstText ("x" "y") "f") -> "x"
(= (hostRelationFirstText $items $fallback)
    (case (get-metatype $items)
        (
            (Expression (hostRelationFirstOf $items $fallback))
            ($_ $fallback)
        )
    )
)

;; The head of an expression, or the fallback for the empty expression.
;; Example: (hostRelationFirstOf () "f") -> "f"
(= (hostRelationFirstOf $items $fallback)
    (if (== $items ())
        $fallback
        (car-atom $items)
    )
)

;; Record an explicit user answer to the question that was asked. The answer
;; counts only while the relation is still Unresolved at the asked revision;
;; anything else is held and changes nothing.
;; Example: after asking, (hostRecordRelationAnswer (RelationAnswer Refuted)) -> (HostInput RelationAnswerRecorded ...)
(= (hostRecordRelationAnswer $answer)
    (case ((get-state &relation-question) $answer)
        (
            (
                ((RelationQuestion $a $b $type $revision Asked) (RelationAnswer $status))
                (hostApplyRelationAnswer $a $b $type $revision $status)
            )
            ((NoRelationQuestion $_) (HostInput Held NoPendingRelationQuestion))
            (((RelationQuestion $_ $_ $_ $_ Pending) $_) (HostInput Held NoPendingRelationQuestion))
            ($_ (HostInput Held InvalidInput))
        )
    )
)

;; Write the user's answer at the asked revision; a stale question is held.
;; Example: (hostApplyRelationAnswer "a" "b" DuplicateOf 1 Confirmed) -> (HostInput RelationAnswerRecorded "a" "b" DuplicateOf Confirmed)
(= (hostApplyRelationAnswer $a $b $type $revision $status)
    (case (cfv2-record-relation-evidence $a $b $type $revision $status user (answer))
        (
            (
                (RelationEvidenceRecorded $_ $_ $_ $_ $_)
                (progn
                    (change-state! &relation-question NoRelationQuestion)
                    (HostInput RelationAnswerRecorded $a $b $type $status)
                )
            )
            ($_
                (progn
                    (change-state! &relation-question NoRelationQuestion)
                    (HostInput Held StaleRelationQuestion)
                )
            )
        )
    )
)
