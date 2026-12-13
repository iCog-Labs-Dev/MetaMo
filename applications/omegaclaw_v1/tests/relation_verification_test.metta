;; Relation verification: Core evidence storage and the host-only writer.
!(import! &self (library lib_import))
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/context))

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
