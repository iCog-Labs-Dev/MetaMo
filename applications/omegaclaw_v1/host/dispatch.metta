;; The ticket ledger (host/ticket_dispatch.pl) owns final checks and invocation;
;; this adapter supplies the concrete MeTTa feasibility gate and installs the host
;; loop's dispatch callbacks. Host bindings/policies default to absent.
!(import! &self (library OmegaClaw-Core src/dispatch))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/ticket_dispatch))
!(import! &self (library MetaMo applications/omegaclaw_v1/budget_accounting))

!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/dispatch.pl)
   (initMetaMoDispatch dispatchRoutingAllowed dispatchNativePolicyGate
    completeHostConversation hostReadPlanRequired completeHostFrame admitHostCommitment
    hostCarryPreparedOperation))
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/host_maintenance.pl)
   (hostMaintenanceStatuses hostMaintenanceRun hostProduceMaintenance))
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/host_episodes.pl)
   (hostRecordEpisode hostFailureCauses))
;; Locked preparation views and operation capture; Python calls the views by name.
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/host_preparation.pl)
   (hostCaptureOperations))
;; Locked configuration installation. Python calls these predicates by name;
;; none is exported to MeTTa.
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/host_provisioning.pl) ())

;; Core holds its dispatch mutex and the IRC route guard from the final snapshot
;; through handler invocation. Check actual transport routing, not just config.
;; Keep the pure feasibility API independent of channel/runtime configuration.
(= (dispatchOperationGate $origin $target $request $operation $global $frame)
   (let $decision (feasibilityGateForRequest $origin $target $request $operation $global $frame)
      (if (!= $decision (GateDecision Admitted Feasible)) $decision
          (dispatchNativeOperationGate $origin $target $request $operation))))

;; Example: routing and host justification can only tighten typed feasibility.
(= (dispatchNativeOperationGate $origin $target $request $operation)
   (let $decision (dispatchNativePolicyGate $origin $target $request $operation)
      (if (!= $decision (GateDecision Admitted Feasible)) $decision
          (case $operation (
             ((PolicyOperation $_ $_ (skill "send") $_ (egress $destinations) $_)
              (if (dispatchRoutingAllowed $destinations)
                  $decision (GateDecision Rejected DestinationMismatch)))
             ($_ $decision))))))

!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_operations.py))

;; Example: the ordinary cycle prepares a read plan before publishing its selection snapshot.
(= (prepareAutomaticReadPlan)
   (progn
      (py-call (host_operations.prepare_automatic_read_plan))
      (hostRefreshContinuation)))

;; Example: revocation after F4.4 admission cannot make the corrected read Ready.
;; Called only by the locked host bridge; a changed resolved command is rejected.
(= (continuationResumeAdmission $admission)
   (case $admission (
      ((ContinuationCorrectionAdmitted $correction $step)
       (let $current (hostAdmitCorrection $correction)
          (case $current (
             ($admission
              (case (continuationPrepareResume $step) (
                 ((ContinuationResumePrepared $plan $evidence $revision $retries)
                  (continuationApplyResume $plan $evidence $revision $retries))
                 ($rejection $rejection))))
             ((ContinuationCorrectionAdmitted $_ $_) (ContinuationRejected StaleAdmission))
             ($_ $current)))))
      ($_ (ContinuationRejected InvalidAdmission)))))

;; Example: an old correction cannot borrow a successor's read permissions.
;; Called under the host lock; the returned step is data, not retry authority.
(= (continuationAdmitCorrection $correction)
   (case (and (!= $correction NoContinuationCorrection)
              (== $correction (hostContinuationCorrection))) (
      (False (ContinuationRejected StaleCorrection))
      (True
       (let* (
          ((ContinuationCorrection (CorrectionTarget $_ $_ $plan $step $_) $_ $path) $correction)
          ($command (cons-atom read-file (cons-atom $path ())))
          ($steps (cons-atom (ExecutionStep $step $command) ()))
          ($admission (hostAdmitContinuation $plan $steps))
       )
          (case $admission (
             ((ContinuationAdmitted $plan ($resolved))
              (ContinuationCorrectionAdmitted $correction $resolved))
             ($_ $admission))))))))

;; Example: an explicit recorded correction resumes before normal capture issues its ticket.
;; F4.5 revalidates under the host lock; absent or rejected corrections never execute.
(= (prepareAutomaticContinuationResume)
   (case (hostContinuationCorrection) (
      (NoContinuationCorrection (ContinuationSkipped NoCorrection))
      ($correction
       (let $admission (hostAdmitCorrection $correction)
          (case $admission (
             ((ContinuationCorrectionAdmitted $_ $_) (hostResumeContinuation $admission))
             ($_ $admission))))))))

;; Example: relative file references become cwd-relative absolute command arguments.
(= (continuationResolveRead $step)
   (let* (
      ($id (index-atom $step 1))
      ($path (index-atom (index-atom $step 2) 1))
      ($resolved (sread (py-call (host_operations.resolve_read_reference $path))))
      ($command (cons-atom read-file (cons-atom $resolved ())))
   )
      (ExecutionStep $id $command)))

;; Example: (HostCommandBinding (write-file "/srv/w") $request $operation) is the
;; write-file root binding; (read-file "/srv/a.txt") is not.
(= (continuationRootBinding $binding $skill)
   (case $binding (
      ((HostCommandBinding ($bound $_) $_ $_)
       (and (== $bound $skill) (continuationWriteSkill $bound)))
      ($_ False))))

;; Example: with root binding (write-file "/srv/w"), the step
;; (ExecutionStep "2" (write-file "a.txt" "hi")) becomes
;; (ExecutionStep "2" (write-file "/srv/w/a.txt" "hi")). Without a binding, or for
;; a path outside the root, the path becomes "" and plan validation rejects it.
(= (continuationResolveWrite $step $bindings)
   (let* (
      ((ExecutionStep $id ($skill $path $content)) $step)
      ($roots (map-atom (filter-atom $bindings $binding (continuationRootBinding $binding $skill))
                 $binding (index-atom (index-atom $binding 1) 1)))
      ($resolved (case $roots (
         (($root) (sread (py-call (host_files.resolve_write_reference $root $path))))
         ($_ ""))))
   )
      ;; cons-atom keeps the command as data; a literal (write-file ...) would run.
      (ExecutionStep $id (cons-atom $skill (cons-atom $resolved (cons-atom $content ()))))))

;; Example: reads resolve against the working directory, writes against the root.
(= (continuationResolveStep $step $bindings)
   (if (== (index-atom (index-atom $step 2) 0) read-file)
       (continuationResolveRead $step)
       (continuationResolveWrite $step $bindings)))

;; Example: (write-file "/srv/w/a.txt" "hi") matches binding (write-file "/srv/w");
;; a read matches only its exact configured command.
(= (continuationStepBinds $command $bound)
   (case ($command $bound) (
      ((($skill $path $_) ($boundSkill $root))
       (tpAllTrue ((continuationWriteSkill $skill) (== $skill $boundSkill)
                   (== (py-call (host_files.path_within_root $root $path)) 1))))
      ($_ (== $command $bound)))))

;; Example: an unbound read is rejected even if its candidate name is supported.
(= (continuationReadGate $step $bindings $bundle $global $frame)
   (let* (
      ((ExecutionStep $_ $command) $step)
      ($matches (filter-atom $bindings $binding
         (let (HostCommandBinding $bound $_ $_) $binding
            (continuationStepBinds $command $bound))))
   )
      (case $matches (
         (() (GateDecision Rejected UnsupportedOperation))
         (($only) (let (HostCommandBinding $_ $request $operation) $only
            (dispatchOperationGate $bundle $bundle $request $operation $global $frame)))
         ($_ (GateDecision Rejected AmbiguousOperation))))))

;; Example: one denied read rejects the whole proposal without returning partial work.
(= (continuationAdmitReads $id $steps $bindings $bundle $global $frame)
   (let* (
      ($resolved (map-atom $steps $step (continuationResolveStep $step $bindings)))
      ($gates (map-atom $resolved $step
         (continuationReadGate $step $bindings $bundle $global $frame)))
      ($rejected (filter-atom $gates $gate (!= $gate (GateDecision Admitted Feasible))))
   )
      (case (and (continuationPlanValid $id $resolved)
                 (tpList ids (map-atom $resolved $step (index-atom (index-atom $step 2) 1)))) (
         (False (ContinuationRejected InvalidPlan))
         (True (case $rejected (
            (() (ContinuationAdmitted $id $resolved))
            ($_ (let (GateDecision $_ $reason) (car-atom $rejected)
               (ContinuationRejected $reason))))))))))

;; Example: provider work runs first, outside the lock; capture then reads the
;; published bundle and captures tickets under the dispatch mutex.
(= (captureHostOperations $bundle)
   (if (== $bundle (activeFrameBundle))
       (progn
          (py-call (host_operations.prepare_pending_operations))
          (hostCaptureOperations))
       ()))
!(change-state! &operation-provider captureHostOperations)
;; Core loop hooks retain the pre-scoring ticket and exact selected arguments.
!(if (== (eval (configureCoreLoopDispatch selectedHostTicket dispatchSelectedHostCommand)) True)
     True (py-call (host_operations.incompatible_core)))
;; The host already selected the exact command; do not ask a model to reproduce it.
!(if (== (eval (configureCoreLoopCommandSource selectedHostCommandPlan)) True)
     True (py-call (host_operations.incompatible_core)))
