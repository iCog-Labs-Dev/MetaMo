;; Optional trusted host capture. Pure composition has no Core dependency.
;; Loading dispatch.metta installs the concrete provider; absent configuration
;; in that mode produces no executable candidates, never legacy fallback.
!(bind! &operation-provider (new-state ()))
!(bind! &selected-host-operation (new-state ()))
!(bind! &operation-admitted-actions (new-state ()))
!(bind! &operation-context (new-state ()))
!(bind! &selected-operation-decision (new-state ()))
!(bind! &selected-operation-commitment (new-state ()))
!(bind! &selected-signal-owner (new-state NoOwner))
!(bind! &last-operation-outcome (new-state ()))
;; One generated command, owned by its capture cycle and host commitment.
;; It is data, never a policy grant or a replacement dispatch ledger.
!(bind! &prepared-host-operation (new-state ()))
;; Exact admitted input, retained by trusted ingress for preparation ownership.
!(bind! &host-response-input (new-state ()))
;; Transport provenance stays host-owned and joins response preparation ownership.
!(bind! &host-transport-input (new-state ()))
;; Host assessment is advisory eligibility, never send readiness or execution authority.
!(bind! &host-task-requirements (new-state ()))
;; Correlate a clarification answer with the exact input and question's dispatch context.
(: RequirementClarificationOwnerType Type)
(: RequirementClarificationOwner (-> Expression Expression RequirementClarificationOwnerType))
!(bind! &host-clarification-question (new-state ()))
;; The selected key belongs to the retained decision. Only validated, consumed
;; respond success publishes the last accepted answer; it is not task completion.
!(bind! &selected-answer-key (new-state ()))
!(bind! &answered-operation-key (new-state ()))
;; Selection association is not part of a ticket snapshot and grants no authority.
!(bind! &selected-clarification-recovery (new-state NoClarificationSelection))

(= (preparedHostBinding)
   (case (get-state &prepared-host-operation) (
      ((PreparedHostOperation $context $owner $command $request $operation $_readiness $key $_routing)
       (if (and (== $context (get-state &operation-context))
                (and (== $owner (commitmentSnapshot))
                     (!= $key (get-state &answered-operation-key))))
           (HostCommandBinding $command $request $operation) ()))
      ($_ ()))))

(= (revokePreparedHostCommand $command)
   (case (get-state &prepared-host-operation) (
      ((PreparedHostOperation $_ $_ $prepared $_ $_ $_ $_ $_)
       (if (== $command $prepared) (change-state! &prepared-host-operation ()) False))
      ($_ False))))

;; A prepared uncertainty question selects the existing clarification candidate only.
;; Example: responseCandidateAvailable cannot relabel this question as a final answer.
(= (preparedRequirementClarification)
   (case (get-state &prepared-host-operation) (
      ((PreparedHostOperation $_ $_ $_ $_ $_ RequirementClarification $_ $_)
       (!= (preparedHostBinding) ()))
      ((PreparedHostOperation $_ $_ $_ $_ $_ RelationQuestion $_ $_)
       (!= (preparedHostBinding) ()))
      ($_ False))))

;; Host-supplied required reads are checked before preparation. Readiness is
;; carried by that same cycle-owned command, never inferred from result text.
;; Example: conversational readiness is explicit and never masquerades as read evidence.
(= (preparedResponseTask $readiness)
    (case $readiness
        (
            ((ReadEvidenceReady $task) $task)
            ((NoToolEvidenceReady Conversation $task) $task)
            ($_ "")
        )
    )
)

;; A ready prepared answer whose assessment found conversation without tools.
;; Example: (NoToolEvidenceReady Conversation "hello") readiness -> True
(= (preparedConversationalResponseReady $bundle)
    (case (get-state &prepared-host-operation) (
        ((PreparedHostOperation $_ $_ $_ $_ $_ (NoToolEvidenceReady Conversation $_) $_ $_)
         (preparedResponseReadyForBundle $bundle))
        ($_ False)
    ))
)

;; Example: only an owned, current prepared command makes this task ready.
(= (preparedResponseReadyForBundle $bundle)
    (case (get-state &prepared-host-operation)
        (
            ((PreparedHostOperation (OperationContext $session $cycle $frame) $_ $_ $_ $_
                $readiness $_key $_routing)
                (let $task (preparedResponseTask $readiness)
                    (tpAllTrue (
                        (!= (preparedHostBinding) ())
                        (== $frame (frameBundleCurrentId $bundle))
                        (hostTaskValuePresent $task)
                        (== (frameStateRuntimeSummary $task 500)
                            (frameRuntimeActiveTask $bundle))
                    ))
                )
            )
            ($_ False)
        )
    )
)

!(bind! &applied-operation-decision (new-state ()))
!(bind! &operation-failure-streak (new-state 0))

(= (operationFeedbackEnabled) (!= (get-state &operation-provider) ()))

;; Session-only correlation, separate from the versioned durable wire contract.
;; Pure motivational composition never needs a host identity provider.
(= (initOperationSession)
   (if (== (get-state &operation-provider) ()) False
       (progn
          (change-state! &operation-context
             (OperationContext (sread (py-call (host_operations.new_session))) 0 ()))
          (eval (let (OperationContext $session $_ $_) (get-state &operation-context)
              (resetSignalObservations $session)))
          (change-state! &selected-host-operation ())
          (change-state! &selected-operation-decision ())
          (change-state! &selected-operation-commitment ())
          (change-state! &selected-signal-owner NoOwner)
          (change-state! &last-operation-outcome ())
          (change-state! &prepared-host-operation ())
          (change-state! &host-response-input ())
          (change-state! &host-transport-input ())
          (change-state! &host-task-requirements ())
          (change-state! &host-clarification-question ())
          (change-state! &selected-answer-key ())
          (change-state! &answered-operation-key ())
          (change-state! &applied-operation-decision ())
          (change-state! &operation-failure-streak 0)
          (change-state! &host-recovery NoRecovery)
          (change-state! &recovery-view NoRecovery)
          (change-state! &operation-feedback (OperationFeedback NoOutcome 0))
          (change-state! &task-execution-observed "")
          (change-state! &host-continuation ())
          (change-state! &continuation-evidence ())
          (change-state! &continuation-applied-decision ())
          (change-state! &continuation-recovery NoContinuationRecovery)
          (change-state! &continuation-plan-revision 0)
          (change-state! &continuation-correction NoContinuationCorrection)
          (change-state! &continuation-retries NoContinuationRetries)
          (change-state! &continuation-clarification NoClarificationObservation)
          (change-state! &selected-clarification-recovery NoClarificationSelection)
          (change-state! &task-continuation-view NoContinuation) True)))

(= (beginOperationCycle $bundle)
   (beginOperationCycleForFrame (frameBundleCurrentId $bundle)))

;; Example: clear last cycle's selection before planning, then publish one final bundle.
(= (beginOperationCycleForFrame $frame)
   (if (== (get-state &operation-provider) ()) False
       (let* (
          ($_ (if (== (get-state &operation-context) ()) (initOperationSession) True))
          ((OperationContext $session $cycle $_frame) (get-state &operation-context)))
          (progn
             (change-state! &selected-host-operation ())
             (change-state! &selected-operation-decision ())
             (change-state! &selected-clarification-recovery NoClarificationSelection)
             (change-state! &operation-context
                (OperationContext $session (+ $cycle 1) $frame))
             (eval (hostCarryPreparedOperation))))))

;; Example: an installed B-then-A plan admits only B's exact command on its first cycle.
;; Filter the published view, preserving duplicates for hostOperationGate to reject.
(= (continuationOperationRows $bundle $rows)
   (case (frameRuntimeContinuation $bundle) (
      (NoContinuation
       (if (== (eval (hostReadPlanRequired)) True)
           (filter-atom $rows $row (!= (index-atom $row 1) execute-skill))
           $rows))
      ((ContinuationView $_ $_ $status $expected)
       (filter-atom $rows $row
          (let (HostOperation $candidate $command $_ $_ $_ $_) $row
             (or (!= $candidate execute-skill)
                 (and (== $status Ready) (== (repr $command) $expected))))))
      ($_ ()))))

(= (captureCandidateOperations $bundle)
   (let $provider (get-state &operation-provider)
      (if (== $provider ()) LegacyCandidateAdmission
          (continuationOperationRows $bundle (eval ($provider (quote $bundle)))))))

(= (hostRowsForCandidate $candidate $rows)
   (filter-atom $rows $row
      (let (HostOperation $name $_ $_ $_ $_ $_) $row (== $name $candidate))))

;; Selection remains candidate-based. Multiple commands for one candidate are
;; ambiguous, so reject that candidate rather than silently choose arguments.
(= (hostOperationGate $bundle $candidate $rows)
   (let $matches (hostRowsForCandidate $candidate $rows)
      (if (== $matches ()) (GateDecision Rejected UnsupportedOperation)
          (if (!= (size-atom $matches) 1)
              (GateDecision Rejected AmbiguousOperation)
              (let (HostOperation $_ $_ $operation $global $frame $_) (car-atom $matches)
                 (eval (dispatchOperationGate $bundle $bundle
                    (AdmissionRequest propose-candidate current-frame $candidate)
                    $operation $global $frame)))))))

(= (pruneHostOperations $bundle $actions $rows)
   (if (== $actions ()) (CandidatePruning (admitted ()) (rejected ()))
       (let* (
          (($head $tail) (decons-atom $actions))
          ($candidate (actionId $head))
          ((GateDecision $admission $reason) (hostOperationGate $bundle $candidate $rows))
          ((CandidatePruning (admitted $admitted) (rejected $rejected))
             (pruneHostOperations $bundle $tail $rows)))
          (if (== $admission Admitted)
              (CandidatePruning (admitted (cons-atom $head $admitted)) (rejected $rejected))
              (CandidatePruning (admitted $admitted)
                 (rejected (cons-atom (CandidateRejection $candidate $reason) $rejected)))))))

(= (admitCapturedOperations $bundle $actions $rows)
   (if (== $rows LegacyCandidateAdmission)
       (CandidatePruning (admitted $actions) (rejected ()))
       (pruneHostOperations $bundle $actions $rows)))

(= (selectedHostCommand)
   (case (get-state &selected-host-operation) (
      ((HostOperation $_ $command $_ $_ $_ $_) $command)
      ($_ ()))))

;; Example: host-selected commands enter Core as data, never model-rewritten text.
;; No selected operation means no action; it cannot enable legacy model fallback.
(= (selectedHostCommandPlan)
   (case (selectedHostCommand) (
      (() (HostCommands ()))
      ($command (HostCommands (cons-atom $command ()))))))

(= (selectedHostTicket)
   (case (get-state &selected-host-operation) (
      ((HostOperation $_ $_ $_ $_ $_ $ticket) $ticket)
      ($_ (DispatchUnavailable MissingDecision)))))

(= (retainSelectedOperation $candidate $rows)
   (let* (
      ($_ (change-state! &selected-operation-commitment (get-state &task-commitment-id)))
      ($_ (change-state! &selected-signal-owner (eval (hostSignalOwner))))
      ($_ (change-state! &selected-host-operation
         (if (or (== $rows LegacyCandidateAdmission) (== $candidate none)) ()
             (let $matches (hostRowsForCandidate $candidate $rows)
                (if (== (size-atom $matches) 1) (car-atom $matches) ()))))))
      (progn
       (change-state! &selected-answer-key
         (case (get-state &prepared-host-operation) (
            ((PreparedHostOperation $context $_ $command $_ $_ $_ $key $_routing)
             (if (and (== $candidate respond)
                      (and (== $context (get-state &operation-context))
                           (== $command (selectedHostCommand)))) $key ()))
            ($_ ()))))
      (change-state! &selected-operation-decision
         (if (== (get-state &operation-context) ()) ()
             (OperationDecision (get-state &operation-context) $candidate
                (selectedHostCommand) (selectedHostTicket))))
      (retainClarificationSelection $candidate (get-state &active-frame-bundle))
      (get-state &selected-operation-decision))))

;; Only documented handler observations establish success; invocation alone
;; does not. Keep the raw result, including error/rejection reasons, untouched.
(= (operationOutcomeStatus $command $result)
   (case $result (
      ((DispatchResult Blocked $_ $_) Blocked)
      ((DispatchResult Executed $_ (Error $_ $_)) Failure)
      ((DispatchResult Executed $_ $value)
       (case (car-atom $command) (
          (read-file (if (== (get-type $value) String) Success Unobserved))
          ;; The sandboxed handler returns a summary string only after writing.
          (write-file (if (== (get-type $value) String) Success Unobserved))
          (append-file (if (== (get-type $value) String) Success Unobserved))
          (send (sendOutcomeStatus $command $result))
          (host-maintenance
           (case $value (((MaintenanceCompleted $_ $_ $count $_)
              (if (> $count 0) Success Unobserved)) ($_ Unobserved))))
          (verify-relation
           (case $value (((RelationVerified $_ $_ $_ $_ $_) Success) ($_ Unobserved))))
          (show-current-frame
           (if (== (get-metatype $value) Expression)
               (if (== $value ()) Unobserved
                   (if (== (car-atom $value) Frame) Success Unobserved)) Unobserved))
          ($_ Unobserved))))
      ($_ Unobserved))))

;; Trusted host callback boundary, not a model skill. Call with quoted data.
;; Correlation is checked against the retained decision, never supplied by a
;; callback itself. Late cycles are rejected in this synchronous MVP.
(= (validateOperationOutcome $outcome)
   (case $outcome (
      ((OperationOutcome
          (OperationDecision (OperationContext $session $cycle $frame) $action $command $ticket)
          (attempted-command $attempt) $status (DispatchResult $dispatchStatus $reason $value))
       (case (get-state &operation-context) (
          ((OperationContext $currentSession $currentCycle $currentFrame)
           (if (!= $session $currentSession) (OutcomeRejected WrongSession)
               (if (!= $cycle $currentCycle) (OutcomeRejected StaleCycle)
                   (if (or (!= $frame $currentFrame)
                           (!= (OperationDecision (OperationContext $session $cycle $frame)
                                  $action $command $ticket)
                               (get-state &selected-operation-decision)))
                       (OutcomeRejected MismatchedDecision)
                       (if (!= $attempt $command) (OutcomeRejected MismatchedCommand)
                           (if (not (or (== $dispatchStatus Executed)
                                      (or (== $dispatchStatus Blocked) (== $dispatchStatus Unobserved))))
                               (OutcomeRejected MalformedOutcome)
                               (if (and (== $command ())
                                        (!= (DispatchResult $dispatchStatus $reason $value)
                                            (DispatchResult Blocked MissingDecision none)))
                                   (OutcomeRejected MalformedOutcome)
                                   (if (== $status (operationOutcomeStatus $command
                                            (DispatchResult $dispatchStatus $reason $value)))
                                       OutcomeValid (OutcomeRejected InconsistentStatus)))))))))
          ($_ (OutcomeRejected MissingSession)))))
      ($_ (OutcomeRejected MalformedOutcome)))))

;; One immutable observation for the selected decision. Only this host entry
;; point publishes the slot; duplicates never reset consumption or feedback.
(= (ingestOperationOutcome $outcome)
   (let $validation (validateOperationOutcome $outcome)
      (if (!= $validation OutcomeValid) $validation
          (let (OperationOutcome $decision $_ $_ $_) $outcome
             (case (get-state &last-operation-outcome) (
                ((OperationOutcome $previousDecision $_ $_ $_)
                 (if (== $decision $previousDecision)
                     (if (== $outcome (get-state &last-operation-outcome))
                         OutcomeDuplicate (OutcomeRejected ConflictingReplay))
                     (progn (change-state! &last-operation-outcome $outcome)
                         (eval (recordExecutionTrace (quote $outcome)))
                         (eval (hostRecordEpisode (quote $outcome)))
                         (eval (optionalHostReasoner Observation (quote $outcome))) OutcomeAccepted)))
                ($_ (progn (change-state! &last-operation-outcome $outcome)
                         (eval (recordExecutionTrace (quote $outcome)))
                         (eval (hostRecordEpisode (quote $outcome)))
                         (eval (optionalHostReasoner Observation (quote $outcome))) OutcomeAccepted))))))))

;; Recovery is persistent host bookkeeping, distinct from one-shot feedback.
;; This bounded single-frame path resolves recovery on a validated success in
;; the same owner, or discards it when its session/frame/commitment ends.
(= (operationRecoveryOwner $frame)
   (case (get-state &operation-context) (
      ((OperationContext $session $_ $_)
       (RecoveryOwner $session $frame
          (get-state &task-commitment-id)))
      ($_ NoOwner))))

(= (operationRecoveryLive)
   (case (commitmentSnapshot) (
      ((CommitmentSnapshot $_ $_ $_ $status $_) (== $status Open))
      (NoCommitment True))))

(= (refreshHostRecovery)
   (let $valid
      (case (get-state &host-recovery) (
         ((HostRecovery $owner)
          (and (== $owner (operationRecoveryOwner (get-state &cfv2-current-frame-id)))
             (and (!= (get-state &cfv2-current-frame-id) ()) (operationRecoveryLive))))
         ($_ False)))
      (progn
         (if $valid True (change-state! &host-recovery NoRecovery))
         (change-state! &recovery-view (if $valid RecoveryPending NoRecovery)))))

(= (recordOperationRecovery $status $frame)
   (case $status (
      (Failure
       (if (== (get-state &selected-operation-commitment) (get-state &task-commitment-id))
           (change-state! &host-recovery (HostRecovery (operationRecoveryOwner $frame)))
           False))
      ;; A delivered question does not resolve the held read that caused it.
      (Success (if (== (hostContinuationRecovery) NoContinuationRecovery)
                   (change-state! &host-recovery NoRecovery) True))
      ($_ True))))

;; Internal maintenance cannot clear an unrelated task failure or recovery hold.
;; Example: observed rent accounting leaves the user's existing failure streak intact.
(= (applyTaskOperationFeedback $command $status $frame)
   (if (isMaintenanceCommand $command) True
      (progn
         (recordOperationRecovery $status $frame)
         (change-state! &operation-failure-streak
            (case $status (
               (Failure (+ (get-state &operation-failure-streak) 1))
               (Success 0) ($_ (get-state &operation-failure-streak))))))))

;; Consume the preceding serialized cycle before publishing another snapshot.
;; A different frame/session/cycle cannot receive this feedback. Keeping only
;; the applied decision is sufficient for the single selected invocation path.
(= (applyOperationOutcome $frame)
   (if (not (operationFeedbackEnabled))
       (change-state! &operation-feedback LegacyFeedback)
       (let* (
          ($_ (change-state! &signal-feedback-reference None))
          ($_ (change-state! &operation-feedback
                 (OperationFeedback NoOutcome (get-state &operation-failure-streak))))
          ($outcome (get-state &last-operation-outcome)))
          (case $outcome (
             ((OperationOutcome
                 (OperationDecision (OperationContext $session $cycle $origin) $action $command $ticket)
                 $_attempt $status $_result)
              (let $decision (OperationDecision
                      (OperationContext $session $cycle $origin) $action $command $ticket)
                 (if (and (== (validateOperationOutcome $outcome) OutcomeValid)
                          (and (== $origin $frame)
                               (!= $decision (get-state &applied-operation-decision))))
                     (progn
                        (change-state! &applied-operation-decision $decision)
                        (recordContinuationClarification $outcome)
                        (if (and (== $action respond) (and (== $status Success)
                                 (!= (get-state &selected-answer-key) ())))
                            (change-state! &answered-operation-key (get-state &selected-answer-key)) True)
                        (applyTaskOperationFeedback $command $status $frame)
                        (change-state! &operation-feedback
                           (OperationFeedback $status (get-state &operation-failure-streak)))
                        (eval (recordSignalOutcome (quote $outcome))))
                     False)))
             ($_ False))))))

;; Host commands and untrusted attempts must match the exact selection. The ticket predates
;; scoring, so final Core checks also reject mutations during/after selection.
(= (dispatchSelectedHostCommand $ticket $command)
   (let* (
      ($decision (get-state &selected-operation-decision))
      ($selectedCommand (selectedHostCommand))
      ($matches (and (== $ticket (selectedHostTicket))
                    (or (== $selectedCommand ()) (== $command $selectedCommand))))
      ($result (if (== $selectedCommand ())
       (DispatchResult Blocked MissingDecision none)
       (if $matches
           (eval (coreDispatchCommand (quote $ticket) (quote $command)))
           (DispatchResult Blocked UnselectedOperation none))))
      ;; Unmatched tickets/commands are rejected attempts, not observations of
      ;; the selected action. Never relabel them with the current decision.
      ;; No selection records canonical empty-command Blocked feedback, so
      ;; arbitrary rejected model attempts cannot overwrite that observation.
      ($_ (if (and $matches (!= $decision ()))
              (ingestOperationOutcome
                 (OperationOutcome $decision (attempted-command $selectedCommand)
                    (operationOutcomeStatus $command $result) $result)) True)))
      (progn (eval (completeHostConversation)) (eval (flushMetaMoTrace)) $result)))
