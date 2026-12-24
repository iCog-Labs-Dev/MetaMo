;; Relation verification evidence, kept beside the host's frame relations.
;;
;; Model-generated relations keep their confidence as a prior. Verification
;; evidence is stored separately, keyed by both frame IDs and the relation type.
;; cfv2-record-relation-evidence is a host-only writer, never an agent skill.
;; Importing this module registers two host hooks: frame initialization clears
;; the evidence, and composition leaves out refuted relations.

(: RelationEvidenceType Type)
(: RelationEvidence (-> Expression Expression Expression Expression Expression Expression Expression RelationEvidenceType))
(: RelationEvidenceResultType Type)
(: RelationEvidenceRecorded (-> Atom Atom Symbol Symbol Number RelationEvidenceResultType))
(: RelationEvidenceRejected (-> Symbol RelationEvidenceResultType))
(: FrameRelationType Type)
(: FrameRelation (-> Atom Atom Symbol Atom Number Symbol FrameRelationType))

!(bind! &cfv2-relation-evidence (new-state ()))

;; Evidence statuses a verification can record.
;; Example: (cfv2-relation-evidence-statuses) -> (Confirmed Refuted Unresolved)
(= (cfv2-relation-evidence-statuses) (Confirmed Refuted Unresolved))

;; Who may supply evidence: the host's fact check or the user's answer.
;; Example: (cfv2-relation-evidence-sources) -> (host-check user)
(= (cfv2-relation-evidence-sources) (host-check user))

;; Example: (cfv2-relation-key (Relation (FrameID-1 "F1") (FrameID-2 "F2") (Class DuplicateOf) ...))
;; -> ("F1" "F2" DuplicateOf)
(= (cfv2-relation-key (Relation (FrameID-1 $a) (FrameID-2 $b) (Class $c) $_ $_))
   ($a $b $c))

;; Example: (cfv2-relation-exists "F1" "F2" DuplicateOf) -> True for a stored relation.
(= (cfv2-relation-exists $a $b $class)
   (!= (filter-atom (get-state &cfv2-relational-space) $relation
          (== (cfv2-relation-key $relation) ($a $b $class)))
       ()))

;; Example: (cfv2-relation-evidence-record "F1" "F2" DuplicateOf) -> the record, or ().
(= (cfv2-relation-evidence-record $a $b $class)
   (let $records (filter-atom (get-state &cfv2-relation-evidence) $record
                    (== (cfv2-evidence-key $record) ($a $b $class)))
      (if (== $records ()) () (car-atom $records))))

;; The key an evidence record is stored under.
;; Example: (cfv2-evidence-key (RelationEvidence (FrameID-1 "F1") (FrameID-2 "F2") (Class DuplicateOf) ...))
;; -> ("F1" "F2" DuplicateOf)
(= (cfv2-evidence-key (RelationEvidence (FrameID-1 $a) (FrameID-2 $b) (Class $c) $_ $_ $_ $_))
   ($a $b $c))

;; Example: an unverified relation has status Unverified and revision 0.
(= (cfv2-relation-evidence-status $a $b $class)
   (case (cfv2-relation-evidence-record $a $b $class)
      ((() Unverified)
       ((RelationEvidence $_ $_ $_ (Status $status) $_ $_ $_) $status))))

;; The evidence revision, 0 before any evidence is recorded.
;; Example: (cfv2-relation-evidence-revision "F1" "F2" DuplicateOf) -> 1 after one record
(= (cfv2-relation-evidence-revision $a $b $class)
   (case (cfv2-relation-evidence-record $a $b $class)
      ((() 0)
       ((RelationEvidence $_ $_ $_ $_ $_ $_ (Revision $revision)) $revision))))

;; Example: (cfv2-record-relation-evidence "F1" "F2" DuplicateOf 0 Refuted host-check (parent-child))
;; records evidence only for a stored relation whose evidence is still at the
;; expected revision. A stale or repeated delivery is rejected and changes nothing.
(= (cfv2-record-relation-evidence $a $b $class $expected $status $source $basis)
   (case (cfv2-relation-evidence-check $a $b $class $expected $status $source)
      ((Accepted
          (let* (($revision (+ $expected 1))
                 ($record (RelationEvidence (FrameID-1 $a) (FrameID-2 $b) (Class $class)
                             (Status $status) (Source $source) (Basis $basis)
                             (Revision $revision)))
                 ($others (filter-atom (get-state &cfv2-relation-evidence) $old
                             (!= (cfv2-evidence-key $old) ($a $b $class))))
                 ($_ (change-state! &cfv2-relation-evidence (cons-atom $record $others))))
             (RelationEvidenceRecorded $a $b $class $status $revision)))
       ($reason (RelationEvidenceRejected $reason)))))

;; Example: a write for an unknown relation is rejected with UnknownRelation.
(= (cfv2-relation-evidence-check $a $b $class $expected $status $source)
   (case ((cfv2-relation-exists $a $b $class)
          (cfv2-member $status (cfv2-relation-evidence-statuses))
          (cfv2-member $source (cfv2-relation-evidence-sources))
          (== $expected (cfv2-relation-evidence-revision $a $b $class)))
      (((False $_ $_ $_) UnknownRelation)
       ((True False $_ $_) InvalidStatus)
       ((True True False $_) InvalidSource)
       ((True True True False) StaleEvidence)
       ((True True True True) Accepted))))

;; Example: (cfv2-member Refuted (Confirmed Refuted)) -> True
(= (cfv2-member $item $items)
   (!= (filter-atom $items $x (== $x $item)) ()))

;; Example: a relation refuted by verification is not Refuted -> False.
(= (cfv2-relation-not-refuted $relation)
   (!= (cfv2-relation-evidence-status-of $relation) Refuted))

;; The evidence status of a stored Relation record.
;; Example: (cfv2-relation-evidence-status-of (Relation (FrameID-1 "F1") ...)) -> Unverified
(= (cfv2-relation-evidence-status-of (Relation (FrameID-1 $a) (FrameID-2 $b) (Class $c) $_ $_))
   (cfv2-relation-evidence-status $a $b $c))

;; Relations of the frame with their verification evidence, for MetaMo's
;; bounded frame-state projection. Refuted relations are included so MetaMo
;; can see the evidence.
;; The host accessor is evaluated at call time: when this module loads first,
;; a direct call would compile as data before the host defines it.
;; Example: (cfv2-get-relations-with-evidence "F1") -> ((FrameRelation "F1" "F2" DuplicateOf r 0.9 Refuted))
(= (cfv2-get-relations-with-evidence $currentframeID)
   (map-atom (eval (cfv2-relations-of $currentframeID)) $relation
        (cfv2-relation-with-evidence $relation)))

;; A stored Relation as a FrameRelation carrying its evidence status.
;; Example: (cfv2-relation-with-evidence (Relation (FrameID-1 "F1") (FrameID-2 "F2") (Class DuplicateOf)
;;   (Reason "r") (Confidence 0.9))) -> (FrameRelation "F1" "F2" DuplicateOf "r" 0.9 Unverified)
(= (cfv2-relation-with-evidence (Relation (FrameID-1 $a) (FrameID-2 $b) (Class $c) (Reason $r) (Confidence $x)))
   (FrameRelation $a $b $c $r $x (cfv2-relation-evidence-status $a $b $c)))

;; Clears all evidence; frame initialization calls this through the host hook.
;; Example: (relationEvidenceReset) -> (get-state &cfv2-relation-evidence) is ()
(= (relationEvidenceReset)
   (change-state! &cfv2-relation-evidence ()))

;; Installs the frame-init reset and the refuted-relation filter. Idempotent, and
;; safe in either load order because the host reads both hooks lazily.
;; Example: (registerRelationEvidence) -> RelationEvidenceRegistered
(= (registerRelationEvidence)
   (progn
      (change-state! &cfv2-init-hook relationEvidenceReset)
      (change-state! &cfv2-relation-filter cfv2-relation-not-refuted)
      RelationEvidenceRegistered))

!(registerRelationEvidence)
