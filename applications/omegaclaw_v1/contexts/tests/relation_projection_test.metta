;; Exact-output regression tests for relation projection and input normalization.
;; Uses the real Core reason compactor; no channel or external service is started.
!(import! &self (library lib_import))
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/context))
!(import! &self (library MetaMo applications/omegaclaw_v1/contexts/context_relations))

;; Collapse keeps all results: each accepted input must produce exactly one
;; fully evaluated record, with field order, endpoint direction, and values intact.
;; Python str converts literal expected text to the same host atom representation
;; as the bridge; it does not compute the expected digest, excerpt, or length.

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b RelatedButSeparate same 0.7 Confirmed)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type RelatedButSeparate) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.7) (evidence-status Confirmed))))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b RelatedButSeparate same 0.7 Confirmed)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type RelatedButSeparate) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.7) (evidence-status Confirmed))))

!(test (collapse (frameStateProjectRelation (Relation (FrameID-1 frame-a) (FrameID-2 frame-b) (Class RelatedButSeparate) (Reason same) (Confidence 0.7))))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type RelatedButSeparate) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.7) (evidence-status Unverified))))

;; Preserve observed same-frame evidence; unverified proposals remain gated.

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Unverified)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type DuplicateOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status VerificationRequired))))

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Confirmed)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type DuplicateOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Confirmed))))

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Refuted)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type DuplicateOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Refuted))))

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Unverified)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type Supersedes) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status VerificationRequired))))

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Confirmed)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type Supersedes) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Confirmed))))

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Refuted)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type Supersedes) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Refuted))))

;; ContinuationOf claims continuity, so an unverified one requires verification.

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b ContinuationOf same 0.7 Unverified)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type ContinuationOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.7) (evidence-status VerificationRequired))))

;; Other types preserve unresolved evidence and boundary confidence values.

!(test (collapse (frameStateProjectRelation (FrameRelation frame-a frame-b RelatedButSeparate same 0 Unresolved)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type RelatedButSeparate) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0) (evidence-status Unresolved))))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b RelatedButSeparate same 1 Refuted)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type RelatedButSeparate) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 1) (evidence-status Refuted))))

;; A 241-character reason becomes a 240-character excerpt (237 + ellipsis),
;; preceded by the digest and original length. Expected text is independent
;; of the production compactor; applying compaction twice would fail this test.

!(test (collapse (frameStateProjectRelation (Relation (FrameID-1 frame-a) (FrameID-2 frame-b) (Class RelatedButSeparate) (Reason xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx) (Confidence 0.7))))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type RelatedButSeparate) (reason (py-call (str "sha256:7dbf05774ebc8b02 chars:241 excerpt:xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx...")))
      (confidence 0.7) (evidence-status Unverified))))

;; Both positional spellings preserve all host observation statuses.
;; The consumer must not turn an observation into a fresh verification request.

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b DuplicateOf same 0.9 Confirmed)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type DuplicateOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Confirmed))))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Confirmed)))) (False))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b DuplicateOf same 0.9 Refuted)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type DuplicateOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Refuted))))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Refuted)))) (False))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b DuplicateOf same 0.9 Unresolved)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type DuplicateOf) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Unresolved))))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Unresolved)))) (False))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Unverified)))) (True))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 Proposed)))) (True))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 VerificationRequired)))) (True))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b DuplicateOf same 0.9 UnknownEvidence)))) (True))

;; Provider relations without evidence still request verification.
!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (Relation (FrameID-1 frame-a) (FrameID-2 frame-b)
      (Class DuplicateOf) (Reason same) (Confidence 0.9))))) (True))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b Supersedes same 0.9 Confirmed)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type Supersedes) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Confirmed))))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Confirmed)))) (False))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b Supersedes same 0.9 Refuted)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type Supersedes) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Refuted))))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Refuted)))) (False))

!(test (collapse (frameStateProjectRelation (Relation frame-a frame-b Supersedes same 0.9 Unresolved)))
   ((FrameStateRelation (source-frame frame-a) (target-frame frame-b)
      (relation-type Supersedes) (reason (py-call (str "sha256:0967115f2813a354 chars:4 excerpt:same")))
      (confidence 0.9) (evidence-status Unresolved))))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Unresolved)))) (False))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Unverified)))) (True))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 Proposed)))) (True))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 VerificationRequired)))) (True))

!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (FrameRelation frame-a frame-b Supersedes same 0.9 UnknownEvidence)))) (True))

;; Provider relations without evidence still request verification.
!(test (collapse (relationNeedsVerification
   (frameStateProjectRelation (Relation (FrameID-1 frame-a) (FrameID-2 frame-b)
      (Class Supersedes) (Reason same) (Confidence 0.9))))) (True))
