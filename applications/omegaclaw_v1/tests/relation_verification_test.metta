;; Relation verification: MetaMo's evidence store over the host's relations, and the host-only writer.
!(import! &self (library lib_import))
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/context))
!(import! &self (library MetaMo applications/omegaclaw_v1/composition))

!(cfv2-init-context-frames)

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "frame-a") (FrameID-2 "frame-b") (Class DuplicateOf)
        (Reason "same request") (Confidence 0.92))))

;; A stored relation starts Unverified at revision 0.
!(test (cfv2-relation-exists "frame-a" "frame-b" DuplicateOf) True)

!(test (cfv2-relation-exists "frame-a" "frame-b" Blocks) False)

!(test (cfv2-relation-evidence-status "frame-a" "frame-b" DuplicateOf) Unverified)

!(test (cfv2-relation-evidence-revision "frame-a" "frame-b" DuplicateOf) 0)

;; Evidence is recorded at the expected revision.
!(test (cfv2-record-relation-evidence "frame-a" "frame-b" DuplicateOf 0 Refuted host-check (parent-child))
    (RelationEvidenceRecorded "frame-a" "frame-b" DuplicateOf Refuted 1))

!(test (cfv2-relation-evidence-status "frame-a" "frame-b" DuplicateOf) Refuted)

!(test (cfv2-relation-evidence-revision "frame-a" "frame-b" DuplicateOf) 1)

;; A repeated or stale delivery is rejected and changes nothing.
!(test (cfv2-record-relation-evidence "frame-a" "frame-b" DuplicateOf 0 Refuted host-check (parent-child))
    (RelationEvidenceRejected StaleEvidence))

!(test (cfv2-record-relation-evidence "frame-a" "frame-b" DuplicateOf 0 Confirmed user (answer))
    (RelationEvidenceRejected StaleEvidence))

!(test (cfv2-relation-evidence-status "frame-a" "frame-b" DuplicateOf) Refuted)

;; Unknown relations, statuses and sources are rejected.
!(test (cfv2-record-relation-evidence "frame-a" "frame-c" DuplicateOf 0 Confirmed host-check ())
    (RelationEvidenceRejected UnknownRelation))

!(test (cfv2-record-relation-evidence "frame-a" "frame-b" DuplicateOf 1 Probable host-check ())
    (RelationEvidenceRejected InvalidStatus))

!(test (cfv2-record-relation-evidence "frame-a" "frame-b" DuplicateOf 1 Confirmed model ())
    (RelationEvidenceRejected InvalidSource))

;; A later accepted update replaces the earlier record at the next revision.
!(test (cfv2-record-relation-evidence "frame-a" "frame-b" DuplicateOf 1 Confirmed user (answer))
    (RelationEvidenceRecorded "frame-a" "frame-b" DuplicateOf Confirmed 2))

!(test (size-atom (get-state &cfv2-relation-evidence)) 1)

;; The model relation itself, including its confidence prior, is unchanged.
!(test (get-state &cfv2-relational-space)
    ((Relation (FrameID-1 "frame-a") (FrameID-2 "frame-b") (Class DuplicateOf)
        (Reason "same request") (Confidence 0.92))))

;; ---------------------------------------------------------------------------
;; Host check over frame facts
;; ---------------------------------------------------------------------------

;; A Frame record with the facts the check compares; other fields are empty.
;; Example: (checkFrame "f" () ("report") "2026-12-01 10:00:00")
(= (checkFrame $id $parent $deliverables $created)
    (Frame (frameID $id) (parent-frameID $parent) (source UserDirective) (priority 0.5)
        (goal-namespace ()) (status Active) (frame-mode Fast) (hypotheses ()) (method ())
        (history-summary "") (modules ()) (budget ()) (constraints ())
        (deliverables $deliverables) (sub-frame-namespace ()) (results ())
        (created-at $created) (updated-at ()) (completed-timestamp ()) (completed-summary ()))
)

!(change-state! &cfv2-current-frame-id ())

!(change-state! &cfv2-active-framespace
    ((checkFrame "same-a" () ("Summarize the report") "2026-12-01 10:00:00")
     (checkFrame "same-b" () ("Summarize the report") "2026-12-01 11:00:00")
     (checkFrame "parent" () ("Plan the release") "2026-12-01 09:00:00")
     (checkFrame "child" "parent" ("Plan the release") "2026-12-01 12:00:00")
     (checkFrame "other" () ("Write the changelog") "2026-12-01 13:00:00")))

;; Identical deliverables confirm a duplicate.
!(test (hostRelationCheck "same-a" "same-b" DuplicateOf)
    (RelationCheck Confirmed (same-deliverables)))

;; A parent and its subgoal are never duplicates, even with equal deliverables.
!(test (hostRelationCheck "child" "parent" DuplicateOf)
    (RelationCheck Refuted (parent-child)))

;; Different deliverables decide nothing for a duplicate claim.
!(test (hostRelationCheck "same-a" "other" DuplicateOf)
    (RelationCheck Unresolved ()))

;; A continuation of its parent is confirmed; one older than its target is refuted.
!(test (hostRelationCheck "child" "parent" ContinuationOf)
    (RelationCheck Confirmed (source-parent-is-target)))

!(test (hostRelationCheck "parent" "child" ContinuationOf)
    (RelationCheck Refuted (source-predates-target)))

!(test (hostRelationCheck "parent" "other" Supersedes)
    (RelationCheck Refuted (source-predates-target)))

!(test (hostRelationCheck "other" "parent" Supersedes)
    (RelationCheck Unresolved ()))

;; A missing frame cannot be checked.
!(test (hostRelationCheck "same-a" "gone" DuplicateOf)
    (RelationCheck Unresolved (missing-frame)))

;; Checking records nothing.
!(test (cfv2-relation-evidence-status "same-a" "same-b" DuplicateOf) Unverified)

;; ---------------------------------------------------------------------------
;; The verify-relation host command
;; ---------------------------------------------------------------------------

;; The current frame lives in Core's frame cache, not the active space.
!(change-state! &cfv2-current-frame-id "same-a")

!(change-state! &cfv2-current-parent-frame-id ())

!(change-state! &cfv2-current-deliverables ("Summarize the report"))

!(change-state! &cfv2-current-created-at "2026-12-01 10:00:00")

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "same-a") (FrameID-2 "same-b") (Class DuplicateOf)
        (Reason "same request") (Confidence 0.40))
     (Relation (FrameID-1 "same-a") (FrameID-2 "other") (Class RelatedButSeparate)
        (Reason "same project") (Confidence 0.70))))

;; The command checks the current frame's pending relation and records the result.
!(test (verify-relation)
    (RelationVerified "same-a" "same-b" DuplicateOf Confirmed (same-deliverables)))

!(test (cfv2-relation-evidence-status "same-a" "same-b" DuplicateOf) Confirmed)

!(test (cfv2-relation-evidence-revision "same-a" "same-b" DuplicateOf) 1)

;; Nothing else is pending: advisory types are never checked.
!(test (verify-relation) (RelationVerificationSkipped NoPendingRelation))

;; A recorded verification is a successful outcome; a skip is not.
!(test (operationOutcomeStatus (sread "(verify-relation)")
    (DispatchResult Executed Feasible
        (RelationVerified "same-a" "same-b" DuplicateOf Confirmed (same-deliverables))))
    Success)

!(test (operationOutcomeStatus (sread "(verify-relation)")
    (DispatchResult Executed Feasible (RelationVerificationSkipped NoPendingRelation)))
    Unobserved)

;; ---------------------------------------------------------------------------
;; User fallback for Unresolved relations
;; ---------------------------------------------------------------------------

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "same-a") (FrameID-2 "other") (Class DuplicateOf)
        (Reason "similar wording") (Confidence 0.95))))

;; An Unresolved check leaves one pending question at the recorded revision.
!(test (verify-relation) (RelationVerified "same-a" "other" DuplicateOf Unresolved ()))

!(test (get-state &relation-question) (RelationQuestion "same-a" "other" DuplicateOf 1 Pending))

;; The question describes each frame by its first deliverable.
!(test (hostRelationSummary "same-a") "Summarize the report")

!(test (hostRelationSummary "other") "Write the changelog")

!(test (hostRelationSummary "gone") "gone")

;; An answer before the question was asked is held and records nothing.
!(test (hostRecordRelationAnswer (RelationAnswer Refuted)) (HostInput Held NoPendingRelationQuestion))

!(test (cfv2-relation-evidence-status "same-a" "other" DuplicateOf) Unresolved)

;; Once asked, an explicit answer records user evidence and clears the question.
!(change-state! &relation-question (RelationQuestion "same-a" "other" DuplicateOf 1 Asked))

!(test (hostRecordRelationAnswer (RelationAnswer Refuted))
    (HostInput RelationAnswerRecorded "same-a" "other" DuplicateOf Refuted))

!(test (cfv2-relation-evidence-status "same-a" "other" DuplicateOf) Refuted)

!(test (cfv2-relation-evidence-revision "same-a" "other" DuplicateOf) 2)

!(test (get-state &relation-question) NoRelationQuestion)

;; A repeated answer has no question to answer.
!(test (hostRecordRelationAnswer (RelationAnswer Confirmed)) (HostInput Held NoPendingRelationQuestion))

;; A question about an older revision is stale and records nothing.
!(change-state! &relation-question (RelationQuestion "same-a" "other" DuplicateOf 1 Asked))

!(test (hostRecordRelationAnswer (RelationAnswer Confirmed)) (HostInput Held StaleRelationQuestion))

!(test (cfv2-relation-evidence-status "same-a" "other" DuplicateOf) Refuted)

;; An unparsed answer is held.
!(change-state! &relation-question (RelationQuestion "same-a" "other" DuplicateOf 2 Asked))

!(test (hostRecordRelationAnswer (HostInput Held InvalidInput)) (HostInput Held InvalidInput))

;; ---------------------------------------------------------------------------
;; Using the evidence
;; ---------------------------------------------------------------------------

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "same-a") (FrameID-2 "other") (Class DuplicateOf)
        (Reason "similar wording") (Confidence 0.95))
     (Relation (FrameID-1 "same-a") (FrameID-2 "same-b") (Class DuplicateOf)
        (Reason "same request") (Confidence 0.40))
     (Relation (FrameID-1 "same-a") (FrameID-2 "parent") (Class ContinuationOf)
        (Reason "follows on") (Confidence 0.60))))

;; Frame composition leaves out the relation the user refuted, even though the
;; model gave it the highest confidence.
!(test (cfv2-get-relation "same-a")
    ((Relation (FrameID-1 "same-a") (FrameID-2 "same-b") (Class DuplicateOf)
        (Reason "same request") (Confidence 0.40))
     (Relation (FrameID-1 "same-a") (FrameID-2 "parent") (Class ContinuationOf)
        (Reason "follows on") (Confidence 0.60))))

!(test (size-atom (cfv2-relations-of "same-a")) 3)

;; MetaMo's projection carries the recorded evidence, including the refutation.
!(test (cfv2-get-relations-with-evidence "same-a")
    ((FrameRelation "same-a" "other" DuplicateOf "similar wording" 0.95 Refuted)
     (FrameRelation "same-a" "same-b" DuplicateOf "same request" 0.40 Confirmed)
     (FrameRelation "same-a" "parent" ContinuationOf "follows on" 0.60 Unverified)))

!(test (map-atom (frameStateBoundRelations (cfv2-get-relations-with-evidence "same-a")) $relation
          (index-atom (index-atom $relation 6) 1))
    (Refuted Confirmed VerificationRequired))

;; Only the unverified relation still needs verification.
!(test (relationsNeedVerification (frameStateBoundRelations (cfv2-get-relations-with-evidence "same-a")))
    True)

!(test (cfv2-record-relation-evidence "same-a" "parent" ContinuationOf 0 Unresolved host-check ())
    (RelationEvidenceRecorded "same-a" "parent" ContinuationOf Unresolved 1))

!(test (relationsNeedVerification (frameStateBoundRelations (cfv2-get-relations-with-evidence "same-a")))
    False)

;; ---------------------------------------------------------------------------
;; Remaining cases
;; ---------------------------------------------------------------------------

!(bind! &frames-before-verification (new-state (get-state &cfv2-active-framespace)))

;; A relation the model was almost sure of is still refuted by the facts.
!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "child") (FrameID-2 "parent") (Class DuplicateOf)
        (Reason "nearly identical") (Confidence 0.99))))

!(test (hostVerifyRelation (Relation (FrameID-1 "child") (FrameID-2 "parent") (Class DuplicateOf)
          (Reason "nearly identical") (Confidence 0.99)))
    (RelationVerified "child" "parent" DuplicateOf Refuted (parent-child)))

!(test (cfv2-get-relation "child") ())

;; An asked question with no answer leaves the relation Unresolved and is never
;; asked again: the relation is no longer pending verification.
!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "other") (FrameID-2 "same-a") (Class Supersedes)
        (Reason "newer request") (Confidence 0.80))))

!(test (verify-relation) (RelationVerified "other" "same-a" Supersedes Unresolved ()))

!(change-state! &relation-question (RelationQuestion "other" "same-a" Supersedes 1 Asked))

!(test (verify-relation) (RelationVerificationSkipped NoPendingRelation))

!(test (get-state &relation-question) (RelationQuestion "other" "same-a" Supersedes 1 Asked))

!(test (cfv2-relation-evidence-status "other" "same-a" Supersedes) Unresolved)

;; No verification, refutation or answer ever merged, removed or rewrote a frame.
!(test (get-state &cfv2-active-framespace) (get-state &frames-before-verification))

;; ---------------------------------------------------------------------------
;; Guards for moving the evidence code between repositories
;; ---------------------------------------------------------------------------

;; Each accessor has exactly one definition, so each call gives exactly one result.
!(test (size-atom (collapse (cfv2-get-relation "other"))) 1)

!(test (size-atom (collapse (cfv2-get-relations-with-evidence "other"))) 1)

!(test (size-atom (collapse (cfv2-relation-evidence-status "other" "same-a" Supersedes))) 1)

;; Frame initialization clears relations and evidence; composition still leaves
;; out refuted relations afterwards, and a reused frame ID starts Unverified.
!(cfv2-init-context-frames)

!(test (get-state &cfv2-relation-evidence) ())

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "child") (FrameID-2 "parent") (Class DuplicateOf)
        (Reason "nearly identical") (Confidence 0.99))))

!(test (cfv2-relation-evidence-status "child" "parent" DuplicateOf) Unverified)

!(test (size-atom (cfv2-get-relation "child")) 1)

!(test (cfv2-record-relation-evidence "child" "parent" DuplicateOf 0 Refuted host-check (parent-child))
    (RelationEvidenceRecorded "child" "parent" DuplicateOf Refuted 1))

!(test (cfv2-get-relation "child") ())
