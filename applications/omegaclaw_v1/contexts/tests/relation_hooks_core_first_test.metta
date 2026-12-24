;; Core's relation hooks without MetaMo, then with MetaMo's evidence registered after Core.
!(import! &self (library lib_import))
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/context))

!(test (cfv2-init-context-frames) CONTEXT-FRAMES-V2-INITIALIZED)

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "a") (FrameID-2 "b") (Class DuplicateOf) (Reason "same") (Confidence 0.9))))

;; Plain Core keeps every relation: no filter is installed.
!(test (size-atom (cfv2-get-relation "a")) 1)

!(test (size-atom (collapse (cfv2-get-relation "a"))) 1)

;; Registering after Core installs the refuted-relation filter and the reset.
!(import! &self (library MetaMo applications/omegaclaw_v1/contexts/relation_evidence))

!(test (cfv2-record-relation-evidence "a" "b" DuplicateOf 0 Refuted host-check ())
    (RelationEvidenceRecorded "a" "b" DuplicateOf Refuted 1))

!(test (cfv2-get-relation "a") ())

!(test (cfv2-init-context-frames) CONTEXT-FRAMES-V2-INITIALIZED)

!(test (get-state &cfv2-relation-evidence) ())

!(test (registerRelationEvidence) RelationEvidenceRegistered)
