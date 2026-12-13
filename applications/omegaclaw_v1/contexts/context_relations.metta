;; Advisory ContextFrames relation projection and verification evidence.
;;
;; Relations cross the ContextFrames -> MetaMo boundary as bounded evidence,
;; never as frame topology or permission to mutate a frame.

(= (frameStateMaxRelations) 10)
;; Stop on either bound without overlapping base clauses. Empty and short
;; input lists must return one prefix rather than fail during deconstruction.
(= (frameStateTake $n $items)
   (if (or (<= $n 0) (== $items ()))
       ()
       (let* (
          (($head $tail) (decons-atom $items))
          ($rest (frameStateTake (- $n 1) $tail)))
          (cons-atom $head $rest))))

;; Core relation types that claim two frames are the same work or continue it.
;; These are checked before they are trusted; other types stay advisory.
(: VerifiedRelationTypeType Type)
(: VerifiedRelationType (-> Symbol VerifiedRelationTypeType))
(VerifiedRelationType DuplicateOf)
(VerifiedRelationType ContinuationOf)
(VerifiedRelationType Supersedes)

;; True for a relation type that must be verified before it is trusted.
;; Example: (relationTypeVerified DuplicateOf) -> True
(= (relationTypeVerified $type)
    (!= (collapse (match &self (VerifiedRelationType $type) True)) ())
)

;; Verification can only gate the cycle when the host can actually run it;
;; otherwise a flagged relation would leave no available work. The host sets
;; this when a verify-relation binding is installed.
!(bind! &relation-verification-available (new-state False))

;; Example: (relationVerificationAvailable) -> False until the host enables it.
(= (relationVerificationAvailable)
    (get-state &relation-verification-available)
)

;; Preserve host-supplied verification observations, including Unresolved.
;; A verified relation type without an observation still requires verification.
;; This is projection only: it neither authenticates evidence nor grants frame
;; mutation authority. The source/target arguments are not inspected.
;; Example: (frameStateRelationEvidence a b DuplicateOf Unverified) -> VerificationRequired
(= (frameStateRelationEvidence $source $target $type $evidence)
    (if (relationTypeVerified $type)
        (case $evidence
            (
                (Confirmed Confirmed)
                (Refuted Refuted)
                (Unresolved Unresolved)
                ($_ VerificationRequired)
            )
        )
        $evidence
    )
)

;; Project a positional FrameRelation into the named fields of
;; FrameStateRelation used by MetaMo. Preserve source/target IDs, relation type,
;; and confidence; compact the reason to a 240-character excerpt with a digest
;; and original-length prefix (the full field can exceed 240 characters). Derive
;; the evidence status using frameStateRelationEvidence above. This conversion
;; neither verifies the relation nor mutates either frame.
(= (frameStateProjectRelation
      (FrameRelation $source $target $type $reason $confidence $evidence))
   (let $status (eval (frameStateRelationEvidence
                        $source $target $type $evidence))
      (FrameStateRelation
         (source-frame $source)
         (target-frame $target)
         (relation-type $type)
         (reason (cfv2-compact-limited $reason 240))
         (confidence $confidence)
         (evidence-status $status))))

;; Core's relation provider emits this named-field Relation shape without an
;; evidence status. Supply Unverified, then use the common projection above
;; (which changes it to VerificationRequired for verified relation types).
(= (frameStateProjectRelation
      (Relation (FrameID-1 $source) (FrameID-2 $target)
                (Class $type) (Reason $reason) (Confidence $confidence)))
   (frameStateProjectRelation
      (FrameRelation $source $target $type $reason $confidence Unverified)))

;; Also accept the positional Relation spelling, forwarding its explicit
;; evidence status through the same projection and status-selection rule.
(= (frameStateProjectRelation
      (Relation $source $target $type $reason $confidence $evidence))
   (frameStateProjectRelation
      (FrameRelation $source $target $type $reason $confidence $evidence)))

;; Only the three shapes above have projection rules. There is no explicit
;; fallback returning () for unknown shapes, nor an explicit filter here;
;; unsupported input therefore must not be assumed to be safely dropped.
(= (frameStateBoundRelations ()) ())
(= (frameStateBoundRelations $relations)
   (let* (
      (($head $tail) (decons-atom $relations))
      ($projected (frameStateProjectRelation $head))
      ($rest (frameStateBoundRelations
               (eval (frameStateTake (- (frameStateMaxRelations) 1) $tail))))
   )
      (cons-atom $projected $rest)))

;; Only a pending verification request triggers verification. Preserved
;; Unresolved observations are not confirmation or an automatic retry request;
;; the host must explicitly request another verification. No status here grants
;; permission to merge or rewrite either frame.
;; Keep this as one structural rule. A broad fallback rule would overlap the
;; VerificationRequired pattern in MeTTa and produce both True and False,
;; allowing an unsafe same-frame branch to survive nondeterministic matching.
(= (relationNeedsVerification (FrameStateRelation $_ $_ $_ $_ $_ (evidence-status $status)))
   (== $status VerificationRequired)
)




(= (relationsNeedVerification $relations)
   (if (== $relations ())
       False
   (let* (
         (($head $tail) (decons-atom $relations))
         ($verificationResult (eval (relationNeedsVerification $head)))
      
      )
      (if $verificationResult
          True
          (eval (relationsNeedVerification $tail))
      )
   )  
   )
)


(= (bundleNeedsRelationVerification $bundle)
   (let (FrameStateBundle $_ $_ $_ (relations $relations) $_)
        (eval $bundle)
      (eval (relationsNeedVerification $relations))))

;; ---------------------------------------------------------------------------
;; Frame-state verification evidence
;; ---------------------------------------------------------------------------
;; The scheduler/ContextFrames layer supplies the result of the explicit
;; verify-frame-state operation. Unknown results are conservative and remain
;; unresolved; they can never be mistaken for confirmation.
(= (verificationEvidenceStatus $result)
   (case $result
      ((Confirmed Confirmed)
       (Refuted Refuted)
       (Unresolved Unresolved)
       ($_ Unresolved))))

(= (makeFrameVerificationEvidence
      (FrameStateRelation
         (source-frame $source)
         (target-frame $target)
         (relation-type $type)
         (reason $reason)
         (confidence $confidence)
         (evidence-status $_))
      $result)
   (FrameVerificationEvidence
      (source-frame $source)
      (target-frame $target)
      (relation-type $type)
      (reason $reason)
      (prior-confidence $confidence)
      (evidence-status (verificationEvidenceStatus $result))
   )
)

(= (frameVerificationStatus $evidence)
   (let (FrameVerificationEvidence $_ $_ $_ $_ $_ (evidence-status $status))
        $evidence
      $status))

;; Capture a typed observation without mutating the input relation. The
;; returned evidence is suitable for a scheduler audit event and is also
;; stored for later relation write-back.
!(bind! &frame-verification-evidence (new-space))
(= (captureFrameVerificationOutcome $relation $result)
   (let $evidence
         (makeFrameVerificationEvidence (eval $relation) $result)
      (let $_ (add-atom &frame-verification-evidence $evidence)
         $evidence)))

(= (frameVerificationEvidence)
   (collapse (match &frame-verification-evidence
      (FrameVerificationEvidence
         (source-frame $source)
         (target-frame $target)
         (relation-type $type)
         (reason $reason)
         (prior-confidence $confidence)
         (evidence-status $status))
      (FrameVerificationEvidence
         (source-frame $source)
         (target-frame $target)
         (relation-type $type)
         (reason $reason)
         (prior-confidence $confidence)
         (evidence-status $status)))))
