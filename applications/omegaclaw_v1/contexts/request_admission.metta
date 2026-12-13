;; Common concrete request gate. Import after context_policy/accessors.
;; Origin/target bundles and resolved policies are supplied by the host for
;; one revision. This module never switches frames or changes host modes.

(= (requestOperation $operation)
   (case $operation (
      ((ModeOperation $_ $inner) $inner)
      ($_ $operation))))

;; Frame statuses Core publishes, as listed in the boundary contract.
;; Abandoned and Superseded are commitment events, not frame statuses.
;; Example: (requestFrameStatusValid Suspended) -> True
(= (requestFrameStatusValid $status)
    (tpContains (Active Focused Suspended Blocked Completed Failed Archived) $status)
)

;; Marks a runtime field that is not a (tag value) pair.
(: FieldTagType Type)
(: InvalidField FieldTagType)

;; Tag of a (tag value) runtime field, or InvalidField.
;; Example: (requestFieldTag (error "")) -> error
(= (requestFieldTag $field)
    (case $field
        (
            (($tag $_) $tag)
            ($_ InvalidField)
        )
    )
)

;; Tags of a runtime field list, in order.
;; Example: (requestFieldTags ((error "") (wake-loops 0))) -> (error wake-loops)
(= (requestFieldTags $fields)
    (if (== $fields ())
        ()
        (let ($head $tail) (decons-atom $fields)
            (cons-atom (requestFieldTag $head) (requestFieldTags $tail))
        )
    )
)

;; True when a list holds no repeated items.
;; Example: (requestListUnique (error wake-loops error)) -> False
(= (requestListUnique $items)
    (== (size-atom $items) (size-atom (unique-atom $items)))
)

;; First item of an expression, or None for the empty expression.
;; Example: (requestHead (FrameStateRuntime (error ""))) -> FrameStateRuntime
(= (requestHead $record)
    (case $record
        (
            (() None)
            ($_ (car-atom $record))
        )
    )
)

;; True for an expression built with the given constructor.
;; Example: (requestIsRecord (FrameStateRuntime) FrameStateRuntime) -> True
(= (requestIsRecord $record $constructor)
    (case (get-metatype $record)
        (
            (Expression (== (requestHead $record) $constructor))
            ($_ False)
        )
    )
)

;; True when every field is a (tag value) pair and each tag occurs once.
;; Example: (requestTagsUnique ((error "") (error "x"))) -> False
(= (requestTagsUnique $fields)
    (let $tags (requestFieldTags $fields)
        (and (not (tpContains $tags InvalidField)) (requestListUnique $tags))
    )
)

;; Runtime records carry optional extension fields; each tag may occur once.
;; Example: (requestRuntimeTagged (FrameStateRuntime (error "") (error "x"))) -> False
(= (requestRuntimeTagged $runtime)
    (if (requestIsRecord $runtime FrameStateRuntime)
        (requestTagsUnique (cdr-atom $runtime))
        False
    )
)

;; Root records are matched as a whole. Passing a field such as (id x) to a
;; function would evaluate it as a call to PeTTa's id function.
;; Example: a root with two (mode ...) fields -> False
(= (requestRootTagged $root)
    (case $root
        (
            (
                (FrameStateRoot (id $_) (current-frame-id $_) (mode $_)
                    (global-budget $_) (global-constraints $_))
                True
            )
            ($_ False)
        )
    )
)

;; Current-frame records have exactly thirteen tagged fields, in order.
;; Example: a current frame with an extra (note ...) field -> False
(= (requestCurrentTagged $current)
    (case $current
        (
            (
                (FrameStateCurrent (id $_) (parent $_) (source $_) (status $_)
                    (frame-mode $_) (priority $_) (goal-summary $_)
                    (history-summary $_) (deliverable-summary $_)
                    (results-summary $_) (budget $_) (constraints $_)
                    (certified-method $_))
                True
            )
            ($_ False)
        )
    )
)

;; Index records hold the active list, then the completed list.
;; Example: (requestIndexTagged (FrameStateIndex (active ()) (completed ()))) -> True
(= (requestIndexTagged $index)
    (case $index
        (
            ((FrameStateIndex (active $_) (completed $_)) True)
            ($_ False)
        )
    )
)

;; Every published record has exactly its tagged fields: no missing, duplicate,
;; reordered or unexpected fields.
;; Example: a root with two (mode ...) fields -> False
(= (requestBundleFieldsValid $bundle)
    (case $bundle
        (
            (
                (FrameStateBundle (root $root) (current $current) (index $index)
                    (relations $_) (runtime $runtime))
                (tpAllTrue
                    (
                        (requestRootTagged $root)
                        (requestCurrentTagged $current)
                        (requestIndexTagged $index)
                        (requestRuntimeTagged $runtime)
                    )
                )
            )
            ($_ False)
        )
    )
)

;; Structure first, then the values that request admission depends on.
;; Example: (requestBundleShapeValid (frameStateForMetaMo)) -> True for a live frame
(= (requestBundleShapeValid $bundle)
    (if (requestBundleFieldsValid $bundle)
        (requestBundleValuesValid $bundle)
        False
    )
)

;; Value checks for a structurally valid bundle: frame ID, modes and status.
;; Example: a bundle whose current frame-mode is Medium -> False
(= (requestBundleValuesValid $bundle)
    (case $bundle
        (
            (
                (FrameStateBundle
                    (root (FrameStateRoot $_ $_ (mode $rootMode) $_ $_))
                    (current (FrameStateCurrent (id $id) $_ $_ (status $status)
                        (frame-mode $mode) $_ $_ $_ $_ $_ $_ $_ $_))
                    $_ $_ $_)
                (tpAllTrue
                    (
                        (tpFrameId $id)
                        (tpContains (Fast Slow) $rootMode)
                        (tpContains (Fast Slow) $mode)
                        (requestFrameStatusValid $status)
                    )
                )
            )
            ($_ False)
        )
    )
)

(= (requestFrameReason $origin $target $requested)
   (case $requested (
      (current-frame
       (if (== (frameBundleCurrentId $origin) (frameBundleCurrentId $target))
           Feasible TargetMismatch))
      ((FrameTarget $id)
       (if (== $id (frameBundleCurrentId $target)) Feasible TargetMismatch))
      ($_ InvalidTarget))))

(= (requestTargetReason $origin $target $kind $requested $operation)
   (case $kind (
      (propose-candidate (requestFrameReason $origin $target $requested))
      (request-attention (requestFrameReason $origin $target $requested))
      (request-frame-switch (case $requested (
         ((FrameTarget $id)
          (if (== $id (frameBundleCurrentId $target)) Feasible TargetMismatch))
         ($_ InvalidTarget))))
      (request-mode-change (case $requested (
         ((ModeTarget $mode)
          (if (tpContains (Fast Slow) $mode)
              (case $operation (
                 ((ModeOperation $actual $_)
                  (if (== $actual $mode) Feasible ModeMismatch))
                 ($_ MissingModeOperation)))
              InvalidTarget))
         ($_ InvalidTarget))))
      ($_ UnsupportedRequest))))

(= (requestHandlerReason $kind $operation)
   (let (PolicyOperation $_ $_ (skill $skill) (permissions $permissions) $_ $_)
           (requestOperation $operation)
      (case $kind (
         (request-frame-switch
          (case $operation (
             ((ModeOperation $_ $_) OperationMismatch)
             ($_ (if (!= $skill "switch-frame") OperationMismatch
                    (if (tpContains $permissions "frames.switch-frame") Feasible PermissionDenied))))))
         (request-mode-change
          (if (!= $skill "switch-mode") OperationMismatch
              (if (tpContains $permissions "frames.switch-mode") Feasible PermissionDenied)))
         ($_ (case $operation (
            ((ModeOperation $_ $_) OperationMismatch)
            ($_ (if (tpContains ("switch-frame" "switch-mode") $skill)
                    OperationMismatch Feasible)))))))))

(= (requestFrameStateReason $origin $target $kind $requested)
   (if (not (frameBundleHasCurrent $target)) NoActiveFrame
       (if (not (frameBundleActive $target)) InactiveFrame
           (let $requiredMode
                   (if (== $kind request-mode-change)
                       (index-atom $requested 1) (frameBundleRootMode $origin))
              (if (== (frameBundleCurrentMode $target) $requiredMode)
                  Feasible FrameModeMismatch)))))

(= (requestPolicyReason $origin $target $kind $requested $candidate $operation $global $frame)
   (let* (
      ((GateDecision $admission $reason)
         (typedOperationPolicyGate $global $frame (requestOperation $operation)
            $candidate (frameBundleCurrentId $target)))
      ($targetReason (requestTargetReason $origin $target $kind $requested $operation)))
      (if (== $admission Rejected) $reason
          (if (!= $targetReason Feasible) $targetReason
              (let $handlerReason (requestHandlerReason $kind $operation)
                 (if (!= $handlerReason Feasible) $handlerReason
                     (requestFrameStateReason $origin $target $kind $requested)))))))

(= (requestAdmissionValidated $origin $target $request $operation $global $frame)
   (case $request (
      ((AdmissionRequest $kind $requested $candidate)
       (let $reason (requestPolicyReason $origin $target $kind $requested
                      $candidate $operation $global $frame)
          (if (!= $reason Feasible)
              (GateDecision Rejected $reason)
              ;; Transitions cannot inherit defer's exemption from Sleep.
              (if (tpContains (request-frame-switch request-mode-change) $kind)
                  (constitutionalModeGate execute-skill)
                  (constitutionalModeGate $candidate)))))
      ($_ (GateDecision Rejected InvalidRequest)))))

(= (requestAdmissionForCandidate $origin $target $request $operation $global $frame)
   (case $request (
      ((AdmissionRequest $_ $_ $candidate)
       (if (requestCandidateValid $candidate)
           (requestAdmissionValidated $origin $target $request $operation $global $frame)
           (GateDecision Rejected InvalidCandidate)))
      ($_ (GateDecision Rejected InvalidRequest)))))

(= (feasibilityGateForRequest $origin $target $request $operation $global $frame)
   (if (not (is-ground ($origin $target $request $operation $global $frame)))
       (GateDecision Rejected InvalidRequest)
       (case $operation (
          ((PolicyOperation $_ (target (SessionTarget $_)) $_ $_ $_ $_)
             (eval (sessionMaintenanceAdmission $origin $target $request $operation $global $frame)))
          ($_
       (if (not (requestBundleShapeValid $origin))
           (GateDecision Rejected InvalidOriginSnapshot)
           (if (not (requestBundleShapeValid $target))
               (GateDecision Rejected InvalidTargetSnapshot)
               (requestAdmissionForCandidate $origin $target $request $operation $global $frame))))))))
