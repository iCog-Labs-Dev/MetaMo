;; Trusted startup only; no configuration API is registered as a command skill.
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_provisioning.py))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_ingress))
!(bind! &last-host-commitment-admission (new-state ()))
!(bind! &last-host-frame-completion (new-state ()))
!(bind! &last-host-task-provisioning (new-state ()))
!(bind! &last-maintenance-production (new-state ()))
;; Example: after Core admits a user frame, open its commitment before selection.
(= (prepareHostStartup)
   (progn
      (change-state! &new-msg-flag (hostInputIsFresh))
      (change-state! &last-host-frame-completion (completeHostFrame))
      (change-state! &last-host-commitment-admission (admitHostCommitment))
      (change-state! &last-host-task-provisioning
         (sread (py-call (host_provisioning.provision_admitted_task))))
      (refreshTaskCommitment)
      (change-state! &last-maintenance-production (produceHostMaintenance))
      1)
)


;; Disabled startup imports no reasoner modules or audit spaces.
;; Example: reasoner=disabled (the default); reasoner=nars or reasoner=pln opts in.
(= (initializeHostReasoner)
   (case (collapse (argk "reasoner")) (
      (() True)
      ((disabled) True)
      (($adapter)
         (progn
            (import! &self (library MetaMo applications/omegaclaw_v1/reasoners/host_reasoner))
            (case (eval (startHostReasoner $adapter)) (
               (True (eval (configureHostReasonerStartupControls)))
               ($error $error)))))
      ($_ (ReasonerStartupRejected InvalidSelection))
   ))
)

;; Install the normal host hooks only after optional reasoner selection succeeds.
;; Example: (initializeHostStartup) -> True for a valid or disabled selection.
(= (initializeHostStartup)
   (progn
      (py-call (host_provisioning.configure_startup))
      (configureTracePrinting (sread (py-call (host_provisioning.startup_trace_printing))))
      (case (initializeHostReasoner) (
         (True
            (progn
               (if (== (eval (configureCoreLoopIngest ingestHostMessage True)) True)
                   True (py-call (host_operations.incompatible_core)))
               (if (== (eval (configureCoreLoopContext metaMoContext)) True)
                   True (py-call (host_operations.incompatible_core)))
               (if (== (eval (configureCoreLoopPrepare prepareHostStartup)) True)
                   True (py-call (host_operations.incompatible_core)))
            ))
         ($rejection $rejection)
      ))
   )
)
