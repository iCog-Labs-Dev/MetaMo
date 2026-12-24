;; MetaMo's evidence registers before Core loads; Core must not undo the registration.
!(import! &self (library lib_import))
!(import! &self (library MetaMo applications/omegaclaw_v1/contexts/relation_evidence))
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/context))

!(test (cfv2-init-context-frames) CONTEXT-FRAMES-V2-INITIALIZED)

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "a") (FrameID-2 "b") (Class DuplicateOf) (Reason "same") (Confidence 0.9))))

!(test (cfv2-record-relation-evidence "a" "b" DuplicateOf 0 Refuted host-check ())
    (RelationEvidenceRecorded "a" "b" DuplicateOf Refuted 1))

!(test (cfv2-get-relation "a") ())

!(test (cfv2-init-context-frames) CONTEXT-FRAMES-V2-INITIALIZED)

!(test (get-state &cfv2-relation-evidence) ())

;; The evidence projection calls Core's raw accessor, which loaded later.
!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "a") (FrameID-2 "b") (Class DuplicateOf) (Reason "same") (Confidence 0.9))))

!(test (cfv2-record-relation-evidence "a" "b" DuplicateOf 0 Refuted host-check ())
    (RelationEvidenceRecorded "a" "b" DuplicateOf Refuted 1))

!(test (cfv2-get-relations-with-evidence "a")
    ((FrameRelation "a" "b" DuplicateOf "same" 0.9 Refuted)))
