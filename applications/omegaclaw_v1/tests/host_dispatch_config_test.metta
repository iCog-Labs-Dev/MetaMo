;; Provision the real session adapter and invoke existing local Core handlers.
;; No channels, LLMs or storage providers are loaded.
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/utils))
!(import! &self (library OmegaClaw-Core src/context))
!(import! &self (library OmegaClaw-Core src/skills))
!(import! &self (library MetaMo applications/omegaclaw_v1/composition))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/dispatch))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_dispatch_config.py))
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_provisioning.py))
!(import! &self fixtures/host_config_fixture.py)
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/tests/fixtures/dispatch.pl)
   (hostBudgetFixturePublish hostBudgetFixtureFrame hostBudgetFixtureRejectProvision
    hostBudgetFixturePolicies hostBudgetFixtureRevoke hostBudgetFixtureReserve
    hostBudgetFixtureSettle hostBudgetFixtureExecutor hostPolicyFixtureWrite))
!(import_prolog_functions_from_file
    (library MetaMo applications/omegaclaw_v1/host/dispatch.pl) (mm_native_binding_request))
(= (maxOutputToken) 256)
(= (wakeupInterval) 1)
(= (getFrameSkillsCompact) (quote (read-file show-current-frame)))
!(bind! &prevmsg (new-state ""))
!(bind! &lastresults (new-state ""))
!(bind! &error (new-state ""))
!(bind! &loops (new-state 1))
!(bind! &nextWakeAt (new-state 0))
!(initContextFrame)
;; Supply a typed host frame identity for the concrete-operation contract.
;; Native Core ID migration is a separate production projection task.
!(change-state! &cfv2-current-frame-id "configured-frame")
!(change-state! &cfv2-current-status Active)
!(change-state! &cfv2-root-mode Fast)
!(change-state! &cfv2-current-frame-mode Fast)
!(setConstitutionalMode Engaged)
!(initMetaMoDispatch)
!(bind! &host-config-path (new-state (py-call (host_config_fixture.setup "bounded"))))
!(bind! &host-read-command (new-state (sread (py-call (host_config_fixture.command)))))
(= (hostReadIntent) (AdmissionRequest propose-candidate current-frame execute-skill))
(= (hostFrameIntent) (AdmissionRequest propose-candidate current-frame search-knowledge))
(= (hostReadTicket) (coreDispatchCapture (hostReadIntent)))

;; Missing config does not authorize even a known Core handler.
!(bind! &missing-ticket (new-state (hostReadTicket)))
!(test (coreDispatchCommand (get-state &missing-ticket) (get-state &host-read-command))
   (DispatchResult Blocked UnsupportedOperation none))
!(test (sread (py-call (host_provisioning.provision (get-state &host-config-path))))
   (HostDispatchConfigured "configured-frame" 2))

;; Exact current-frame aliases share host lookup; another frame retains its own target.
!(test (mm_native_binding_request
    (AdmissionRequest propose-candidate (FrameTarget "configured-frame") execute-skill))
    (AdmissionRequest propose-candidate current-frame execute-skill))

!(test (mm_native_binding_request
    (AdmissionRequest propose-candidate (FrameTarget "another-frame") execute-skill))
    (AdmissionRequest propose-candidate (FrameTarget "another-frame") execute-skill))

!(bind! &allowed-ticket (new-state (hostReadTicket)))
!(test (coreDispatchCommand (get-state &allowed-ticket) (get-state &host-read-command))
   (DispatchResult Executed Feasible "observed local file content"))
!(bind! &after-first-charge (new-state (get-state &budget-account-state)))
!(test (budgetAvailability (BudgetAccountId "host" Global "commands" "units"))
    (ResourceBudget "commands" "units" 9 Open))
!(test (budgetAvailability (BudgetAccountId "host" (FrameTarget "configured-frame") "commands" "units"))
    (ResourceBudget "commands" "units" 1 Open))
!(test (coreDispatchCommand (get-state &allowed-ticket) (get-state &host-read-command))
   (DispatchResult Executed Feasible "observed local file content"))
!(test (get-state &budget-account-state) (get-state &after-first-charge))
!(test (coreDispatchCommand (hostReadTicket) (quote (read-file "/unregistered/path")))
   (DispatchResult Blocked UnsupportedOperation none))
!(test (coreDispatchCommand (hostReadTicket) (quote (read-file (change-state! &error "injected"))))
   (DispatchResult Blocked UnsupportedOperation none))
!(test (get-state &error) "")
!(test (coreDispatchCommand (hostReadTicket) (quote (shell "pwd")))
   (DispatchResult Blocked UnsupportedOperation none))
!(test (coreDispatchCommand (hostReadTicket) (quote (show-current-frame)))
   (DispatchResult Blocked UnsupportedOperation none))
!(test (coreDispatchCommand (coreDispatchCapture (hostFrameIntent)) (quote (show-current-frame)))
   (DispatchResult Executed Feasible (cfv2-current-frame)))
!(test (budgetAvailability (BudgetAccountId "host" (FrameTarget "configured-frame") "commands" "units"))
    (ResourceBudget "commands" "units" 0 Open))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))

;; Atomic reprovision replaces prior bindings and invalidates outstanding work.
!(bind! &old-ticket (new-state (hostReadTicket)))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "permission-denied"))))
!(test (coreDispatchCommand (get-state &old-ticket) (get-state &host-read-command))
   (DispatchResult Blocked StaleSnapshot none))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked PermissionDenied none))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "global-denied"))))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked SkillNotAllowed none))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "budget-denied"))))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked BudgetExhausted none))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "constraint-denied"))))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked ConstraintDenied none))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "cost-denied"))))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked ConstraintDenied none))
;; Invalid configuration preserves the installed restriction.
!(test (py-call (host_config_fixture.rejects_invalid)) 1)
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked ConstraintDenied none))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "empty"))))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
   (DispatchResult Blocked UnsupportedOperation none))

;; Live accounting reaches normal capture/admission and final Core invocation.
;; Updates below simulate host metering; automatic dispatch charging is item 1.3.
(= (hostBudgetId $scope)
    (BudgetAccountId "host" $scope "commands" "units")
)

(= (hostBudgetState $globalSpent $globalReserved $frameSpent $frameReserved)
    (BudgetAccounts
        ((BudgetAccount (hostBudgetId Global) 10 $globalSpent $globalReserved Open 1)
         (BudgetAccount (hostBudgetId (FrameTarget "configured-frame"))
            2 $frameSpent $frameReserved Open 1)) ())
)

;; Example: this traverses the actual production provider, not a pure gate fixture.
(= (hostBudgetAdmission)
    (let*
        (
            ($bundle (frameStateForMetaMo))
            ($_ (setActiveFrameBundle $bundle))
            ($rows (captureCandidateOperations $bundle))
        )
        (hostOperationGate $bundle execute-skill $rows)
    )
)

;; Example: both installed scopes expose their live command availability.
(= (hostBudgetPublishedAmounts)
    (map-atom (hostBudgetFixturePolicies) $scope
        (index-atom (index-atom (index-atom $scope 6) 1) 0))
)

;; Earlier real invocations consumed two units. Reset only this fixture's meter
;; state to isolate the availability cases below; provisioning cannot reset it.
!(hostBudgetFixturePublish (hostBudgetState 0 0 0 0))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(test (budgetAvailability (hostBudgetId Global)) (ResourceBudget "commands" "units" 10 Open))
!(test (budgetAvailability (hostBudgetId (FrameTarget "configured-frame")))
    (ResourceBudget "commands" "units" 2 Open))

!(hostBudgetFixturePublish (hostBudgetState 7 3 0 0))
!(test (hostBudgetPublishedAmounts)
    ((ResourceBudget "commands" "units" 0 Open) (ResourceBudget "commands" "units" 2 Open)))
!(test (hostBudgetAdmission) (GateDecision Rejected BudgetExhausted))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))

!(hostBudgetFixturePublish (hostBudgetState 0 0 1 1))
!(test (hostBudgetAdmission) (GateDecision Rejected BudgetExhausted))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))

!(hostBudgetFixturePublish (hostBudgetState 7 2 1 0))
!(test (hostBudgetPublishedAmounts)
    ((ResourceBudget "commands" "units" 1 Open) (ResourceBudget "commands" "units" 1 Open)))
!(test (hostBudgetAdmission) (GateDecision Admitted Feasible))

;; Repeated policy installation and task revocation never replenish accounts.
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(test (get-state &budget-account-state) (hostBudgetState 7 2 1 0))
!(hostBudgetFixtureRevoke)
!(test (get-state &budget-account-state) (hostBudgetState 7 2 1 0))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(test (get-state &budget-account-state) (hostBudgetState 7 2 1 0))

;; Native symbol frame IDs remain distinct from strings. Returning to the old
;; frame retains its balance; a new frame cannot replenish the global account.
!(hostBudgetFixtureFrame frame-next)
!(test (budgetAvailability (hostBudgetId Global)) (ResourceBudget "commands" "units" 1 Open))
!(test (budgetAvailability (hostBudgetId (FrameTarget frame-next)))
    (ResourceBudget "commands" "units" 2 Open))
!(test (budgetAvailability (hostBudgetId (FrameTarget "frame-next")))
    (BudgetAccountingRejected MissingBudgetAccount))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(test (budgetAvailability (hostBudgetId (FrameTarget "configured-frame")))
    (ResourceBudget "commands" "units" 1 Open))

;; A tighter policy ceiling still wins over accounting availability.
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "budget-denied"))))
!(test (hostBudgetPublishedAmounts)
    ((ResourceBudget "commands" "units" 1 Open) (ResourceBudget "commands" "units" 0 Open)))
!(test (hostBudgetAdmission) (GateDecision Rejected BudgetExhausted))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))

;; Existing reservation records also survive provisioning and reduce admission.
!(test (hostBudgetFixtureReserve (DispatchTicket "host-budget-reservation")
    (BudgetOperation (quote (show-current-frame))
        (PolicyOperation (candidate search-knowledge) (target "configured-frame")
            (skill "show-current-frame") (permissions ("frames.read")) (egress ())
            (costs ((ResourceCost "commands" "units" 1)))))
    ((AccountCost (hostBudgetId Global) 1)
     (AccountCost (hostBudgetId (FrameTarget "configured-frame")) 1)))
    (BudgetReserved (DispatchTicket "host-budget-reservation")
        ((AccountCost (hostBudgetId Global) 1)
         (AccountCost (hostBudgetId (FrameTarget "configured-frame")) 1))))
!(bind! &reserved-host-budget (new-state (get-state &budget-account-state)))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(test (get-state &budget-account-state) (get-state &reserved-host-budget))
!(test (hostBudgetAdmission) (GateDecision Rejected BudgetExhausted))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))

;; A balance update after ticket capture is revalidated at final invocation.
!(hostBudgetFixturePublish (hostBudgetState 0 0 0 0))
!(bind! &accounting-ticket (new-state (hostReadTicket)))
!(hostBudgetFixturePublish (hostBudgetState 9 1 0 0))
!(test (coreDispatchCommand (get-state &accounting-ticket) (get-state &host-read-command))
    (DispatchResult Blocked StaleSnapshot none))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))

;; Even an out-of-contract state write with unchanged availability cannot reuse
;; a ticket: the host snapshot retains accounting revisions, not only balances.
!(hostBudgetFixturePublish (hostBudgetState 7 2 1 0))
!(bind! &revision-ticket (new-state (hostReadTicket)))
!(change-state! &budget-account-state (hostBudgetState 8 1 1 0))
!(test (coreDispatchCommand (get-state &revision-ticket) (get-state &host-read-command))
    (DispatchResult Blocked StaleSnapshot none))

;; Closed accounting cannot be reopened by an Open configured policy.
!(hostBudgetFixturePublish (BudgetAccounts
    ((BudgetAccount (hostBudgetId Global) 10 0 0 Closed 2)
     (BudgetAccount (hostBudgetId (FrameTarget "configured-frame")) 2 0 0 Open 1)) ()))
!(test (hostBudgetAdmission) (GateDecision Rejected BudgetExhausted))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(test (budgetAvailability (hostBudgetId Global)) (ResourceBudget "commands" "units" 10 Closed))

;; Missing accounts and corrupt storage cannot fall back to configured limits.
!(hostBudgetFixturePublish (BudgetAccounts () ()))
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidGlobalPolicy))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked InvalidGlobalPolicy none))
!(hostBudgetFixturePublish (BudgetAccounts
    ((BudgetAccount (hostBudgetId Global) 10 0 0 Open 1)) ()))
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidFramePolicy))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked InvalidFramePolicy none))
!(hostBudgetFixturePublish (BudgetAccounts Broken ()))
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidGlobalPolicy))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked InvalidGlobalPolicy none))
!(test (hostBudgetFixtureRejectProvision) True)
!(test (get-state &budget-account-state) (BudgetAccounts Broken ()))
!(hostBudgetFixturePublish BudgetAccountsUninitialized)
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidGlobalPolicy))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked InvalidGlobalPolicy none))

;; Raw native constraints must not be lost in compacted prompt summaries.
!(hostBudgetFixturePublish (hostBudgetState 0 0 0 0))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(bind! &native-root-constraints (new-state (get-state &cfv2-global-constraints)))
!(bind! &native-frame-constraints (new-state (get-state &cfv2-current-constraints)))
!(bind! &native-source (new-state (get-state &cfv2-current-source)))
!(bind! &before-native-rejection (new-state (get-state &budget-account-state)))
!(bind! &native-constraint-ticket (new-state (hostReadTicket)))
!(hostPolicyFixtureWrite "&cfv2-global-constraints"
    (append (get-state &native-root-constraints) ((Constraint UnimplementedSafety "unsupported"))))
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidGlobalPolicy))
!(test (coreDispatchCommand (get-state &native-constraint-ticket) (get-state &host-read-command))
    (DispatchResult Blocked StaleSnapshot none))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked InvalidGlobalPolicy none))
!(setConstitutionalMode Rumination)
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidGlobalPolicy))
!(setConstitutionalMode Engaged)
!(hostPolicyFixtureWrite "&cfv2-global-constraints" (get-state &native-root-constraints))
!(hostPolicyFixtureWrite "&cfv2-current-constraints" ((Constraint UnimplementedSafety "unsupported")))
!(test (hostBudgetAdmission) (GateDecision Rejected InvalidFramePolicy))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked InvalidFramePolicy none))
!(hostPolicyFixtureWrite "&cfv2-current-constraints" (get-state &native-frame-constraints))
!(setActiveFrameBundle (frameStateForMetaMo))
!(bind! &cached-native-operation-rows (new-state (captureCandidateOperations (activeFrameBundle))))
!(hostPolicyFixtureWrite "&cfv2-current-constraints" ((DenySkill "read-file")))
;; Cached operation metadata cannot omit a newly imposed native restriction.
!(test (hostOperationGate (frameStateForMetaMo) execute-skill (get-state &cached-native-operation-rows))
    (GateDecision Rejected ConstraintDenied))
!(test (hostBudgetAdmission) (GateDecision Rejected ConstraintDenied))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked ConstraintDenied none))
!(test (get-state &budget-account-state) (get-state &before-native-rejection))
!(hostPolicyFixtureWrite "&cfv2-current-constraints" (get-state &native-frame-constraints))

;; Autonomous frames have no supported host justification, even with grants and
;; an active frame. Posture changes cannot promote the denied candidate.
!(hostPolicyFixtureWrite "&cfv2-current-source" AgentDirective)
!(test (hostBudgetAdmission) (GateDecision Rejected UnjustifiedAutonomousSideEffects))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked UnjustifiedAutonomousSideEffects none))
!(setConstitutionalMode Rumination)
!(test (hostBudgetAdmission) (GateDecision Rejected UnjustifiedAutonomousSideEffects))
!(setConstitutionalMode Engaged)
!(hostPolicyFixtureWrite "&cfv2-current-source" (get-state &native-source))
!(test (get-state &budget-account-state) (get-state &before-native-rejection))
!(test (hostBudgetAdmission) (GateDecision Admitted Feasible))

;; Example: feasible metadata is insufficient without an exact host-bound operation.
(= (nativeUnboundOperationGate)
    (let*
        (
            ($bundle (frameStateForMetaMo))
            (($global $frame) (hostBudgetFixturePolicies))
        )
        (dispatchOperationGate $bundle $bundle
            (AdmissionRequest propose-candidate current-frame execute-skill)
            (PolicyOperation (candidate execute-skill) (target "configured-frame")
                (skill "read-file") (permissions ("files.read")) (egress ())
                (costs ((ResourceCost "commands" "units" 1))))
            $global $frame)
    )
)

!(test (nativeUnboundOperationGate) (GateDecision Rejected MissingHostJustification))

;; All operational classes respect native budget closure, including inspection.
!(bind! &native-open-budget (new-state (get-state &cfv2-global-budget)))
!(hostPolicyFixtureWrite "&cfv2-global-budget"
    (ResourceBudget (max-output-tokens 256) (max-command-lines 5) (wake-interval 1) (status Closed)))
!(test (hostBudgetAdmission) (GateDecision Rejected BudgetExhausted))
!(test (coreDispatchCommand (coreDispatchCapture (hostFrameIntent)) (quote (show-current-frame)))
    (DispatchResult Blocked BudgetExhausted none))
!(hostPolicyFixtureWrite "&cfv2-global-budget" (get-state &native-open-budget))

;; Real production charging: two captured decisions cannot reuse the same balance.
!(hostBudgetFixturePublish (hostBudgetState 0 0 0 0))
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))
!(bind! &first-spender (new-state (hostReadTicket)))
!(bind! &competing-spender (new-state (hostReadTicket)))
!(test (coreDispatchCommand (get-state &first-spender) (get-state &host-read-command))
    (DispatchResult Executed Feasible "observed local file content"))
!(test (coreDispatchCommand (get-state &competing-spender) (get-state &host-read-command))
    (DispatchResult Blocked StaleSnapshot none))
!(test (budgetAvailability (hostBudgetId Global)) (ResourceBudget "commands" "units" 9 Open))

;; Duplicate callbacks charge once; a forged successful result cannot settle.
!(bind! &settled-budget (new-state (get-state &budget-account-state)))
!(test (hostBudgetFixtureSettle (get-state &first-spender) (get-state &host-read-command)
    (DispatchResult Executed Feasible "observed local file content"))
    (BudgetSettled (DispatchTicket (index-atom (get-state &first-spender) 1))
        ((AccountCost (hostBudgetId Global) 1)
         (AccountCost (hostBudgetId (FrameTarget "configured-frame")) 1))))
!(test (get-state &budget-account-state) (get-state &settled-budget))
!(test (hostBudgetFixtureSettle (get-state &first-spender) (get-state &host-read-command)
    (DispatchResult Executed Feasible "forged usage observation"))
    (BudgetAccountingRejected MismatchedOutcome))
!(test (get-state &budget-account-state) (get-state &settled-budget))

;; A failed read is a completed handler invocation, not a zero-cost operation.
!(py-call (host_config_fixture.remove_file))
!(bind! &failed-read-ticket (new-state (hostReadTicket)))
!(test (coreDispatchCommand (get-state &failed-read-ticket) (get-state &host-read-command))
    (DispatchResult Executed Feasible (Error read-file FileUnavailable)))
!(test (budgetAvailability (hostBudgetId (FrameTarget "configured-frame")))
    (ResourceBudget "commands" "units" 0 Open))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetExhausted none))
!(py-call (host_config_fixture.replace_file_content))

;; A frame reservation failure cannot leave the global scope partially debited.
!(hostBudgetFixturePublish (BudgetAccounts
    ((BudgetAccount (hostBudgetId Global) 10 0 0 Open 1)
     (BudgetAccount (hostBudgetId (FrameTarget "configured-frame"))
        2 0 0 Open 9007199254740991)) ()))
!(bind! &before-reservation-denial (new-state (get-state &budget-account-state)))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked BudgetRevisionExhausted none))
!(test (get-state &budget-account-state) (get-state &before-reservation-denial))

!(hostBudgetFixturePublish (hostBudgetState 0 0 0 0))

;; A verify-relation binding makes relation verification available; replacing
;; the configuration without it withdraws availability.
!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "verify"))))

!(test (relationVerificationAvailable) True)

;; The command runs through Core dispatch with a captured ticket, like any other
;; configured operation, and records host-check evidence.
!(change-state! &cfv2-current-deliverables ("Inspect the configured frame"))

!(change-state! &cfv2-current-created-at "2026-12-01 10:00:00")

!(change-state! &cfv2-active-framespace
    ((Frame (frameID "twin-frame") (parent-frameID ()) (source UserDirective) (priority 0.5)
        (goal-namespace ()) (status Active) (frame-mode Fast) (hypotheses ()) (method ())
        (history-summary "") (modules ()) (budget ()) (constraints ())
        (deliverables ("Inspect the configured frame")) (sub-frame-namespace ()) (results ())
        (created-at "2026-12-01 11:00:00") (updated-at ()) (completed-timestamp ())
        (completed-summary ()))))

!(change-state! &cfv2-relational-space
    ((Relation (FrameID-1 "configured-frame") (FrameID-2 "twin-frame") (Class DuplicateOf)
        (Reason "same request") (Confidence 0.30))))

!(test (coreDispatchCommand
          (coreDispatchCapture (AdmissionRequest propose-candidate current-frame verify-frame-state))
          (quote (verify-relation)))
    (DispatchResult Executed Feasible
        (RelationVerified "configured-frame" "twin-frame" DuplicateOf Confirmed (same-deliverables))))

!(test (cfv2-relation-evidence-status "configured-frame" "twin-frame" DuplicateOf) Confirmed)

!(py-call (host_provisioning.provision (py-call (host_config_fixture.write "allowed"))))

!(test (relationVerificationAvailable) False)

;; A lost callback after a visible effect holds both scopes and never auto-refunds.
!(hostBudgetFixturePublish (hostBudgetState 0 0 0 0))
!(bind! &budget-test-effects (new-state 0))
!(hostBudgetFixtureExecutor uncertain)
!(bind! &uncertain-budget-ticket (new-state (hostReadTicket)))
!(test (coreDispatchCommand (get-state &uncertain-budget-ticket) (get-state &host-read-command))
    (DispatchResult Unobserved ExecutionUncertain none))
!(test (get-state &budget-test-effects) 1)
!(test (budgetAvailability (hostBudgetId Global)) (ResourceBudget "commands" "units" 9 Open))
!(test (budgetAvailability (hostBudgetId (FrameTarget "configured-frame")))
    (ResourceBudget "commands" "units" 1 Open))
!(bind! &pending-budget (new-state (get-state &budget-account-state)))
!(test (coreDispatchCommand (get-state &uncertain-budget-ticket) (get-state &host-read-command))
    (DispatchResult Unobserved ExecutionUncertain none))
!(test (get-state &budget-test-effects) 1)
!(test (get-state &budget-account-state) (get-state &pending-budget))
!(test (hostBudgetFixtureSettle (get-state &uncertain-budget-ticket) (get-state &host-read-command)
    (DispatchResult Unobserved ExecutionUncertain none))
    (BudgetAccountingPending (get-state &uncertain-budget-ticket) UsageUnknown))
!(test (get-state &budget-account-state) (get-state &pending-budget))
!(test (hostBudgetFixtureSettle (get-state &uncertain-budget-ticket) (get-state &host-read-command)
    (DispatchResult Executed Feasible "invented success"))
    (BudgetAccountingRejected MismatchedOutcome))
!(test (get-state &budget-account-state) (get-state &pending-budget))
!(test (coreDispatchCommand (hostReadTicket) (get-state &host-read-command))
    (DispatchResult Blocked OutstandingInvocation none))
!(hostBudgetFixtureExecutor normal)

!(test (py-call (host_config_fixture.cleanup)) 1)
