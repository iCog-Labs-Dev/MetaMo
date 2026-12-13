;; Focused tests for context and constitutional policy gates.

!(import! &self (library lib_import))
!(import! &self "../../../../../repos/OmegaClaw-Core/src/helper.py")
!(import! &self ../../../../../repos/OmegaClaw-Core/src/context)
!(import! &self (library MetaMo core/state))
!(import! &self (library MetaMo core/state_accessors))
!(import! &self (library MetaMo core/helper))
!(import! &self (library MetaMo core/helpers.py))
!(import! &self (library MetaMo applications/omegaclaw_v1/utils))
!(import! &self (library MetaMo applications/omegaclaw_v1/mode_layer))
!(import! &self (library MetaMo applications/omegaclaw_v1/context_integration))

(= (policyTestBundle)
   (FrameStateBundle
      (root (FrameStateRoot (id policy-root) (current-frame-id "policy-frame") (mode Fast)
             (global-budget root-budget) (global-constraints root-constraints)))
      (current (FrameStateCurrent
         (id "policy-frame")
         (parent ())
         (source PolicySource)
         (status Active)
         (frame-mode Fast)
         (priority 0.8)
         (goal-summary goal)
         (history-summary history)
         (deliverable-summary deliverable)
         (results-summary results)
         (budget (ResourceBudget 10 10 units (status Open)))
         (constraints constraints)
         (certified-method method)))
      (index (FrameStateIndex (active ()) (completed ())))
      (relations ())
      (runtime (FrameStateRuntime
         (new-message False)
         (message-present False)
         (message-summary "")
         (task-open True)
         (task-execution-observed "")
         (active-task-summary task)
         (last-results-summary "")
         (error "")
         (wake-loops 0)
         (next-wake-at 0)
         (budget-state (ResourceBudget 10 10 units (status Open)))))))

!(test (candidateRequiresFrame respond) False)
!(test (candidateRequiresFrame execute-skill) True)
!(test (candidateRequiresFrame verify-frame-state) True)
!(test (candidateRequiresFrame plan-goal) True)
!(test (candidateRequiresFrame none) False)

!(test (candidateRequiresFrame unknown-candidate) True)

!(test (candidateRegistered respond) True)

!(test (candidateRegistered none) True)

!(test (candidateRegistered unknown-candidate) False)

;; Budgets are open only with status Open and nonzero capacity.

;; A frame budget in the tagged layout Core publishes.
;; Example: (namedBudget 6000 5 Open)
(= (namedBudget $tokens $lines $status)
    (ResourceBudget (max-output-tokens $tokens) (max-command-lines $lines)
        (wake-interval 60) (status $status))
)

!(test (frameBundleBudgetOpenValue (namedBudget 6000 5 Open)) True)

!(test (frameBundleBudgetOpenValue (ResourceBudget 10 10 units (status Open))) True)

!(test (frameBundleBudgetOpenValue (namedBudget 6000 5 Closed)) False)

!(test (frameBundleBudgetOpenValue (namedBudget 6000 5 Exhausted)) False)

!(test (frameBundleBudgetOpenValue (namedBudget 6000 5 Unknown)) False)

!(test (frameBundleBudgetOpenValue (namedBudget 0 5 Open)) False)

!(test (frameBundleBudgetOpenValue (namedBudget 6000 0 Open)) False)

!(test (frameBundleBudgetOpenValue (namedBudget 6000 "5" Open)) False)

!(test (frameBundleBudgetOpenValue open-budget) False)

!(test (frameBundleBudgetOpenValue ()) False)

!(test (frameBundleBudgetOpenValue (ResourceBudget (status Open))) False)

;; Unregistered candidates are rejected before the frame checks run.
!(test (contextPolicyGate (policyTestBundle) unknown-candidate)
      (GateDecision Rejected InvalidCandidate))

!(test (feasibilityGate (policyTestBundle) unknown-candidate)
      (GateDecision Rejected InvalidCandidate))

!(test (contextPolicyGateFacts False False False False False)
      (GateDecision Admitted Feasible))
!(test (contextPolicyGateFacts True False True True True)
      (GateDecision Rejected NoActiveFrame))
!(test (contextPolicyGateFacts True True False True True)
      (GateDecision Rejected InactiveFrame))
!(test (contextPolicyGateFacts True True True False True)
      (GateDecision Rejected FrameModeMismatch))
!(test (contextPolicyGateFacts True True True True False)
      (GateDecision Rejected BudgetExhausted))
!(test (contextPolicyGateFacts True True True True True)
      (GateDecision Admitted Feasible))

!(setConstitutionalMode Sleep)
!(test (constitutionalModeGate execute-skill)
      (GateDecision Rejected SleepModeOperationalWork))
!(test (constitutionalModeGate respond)
      (GateDecision Admitted Feasible))
!(setConstitutionalMode Engaged)

!(test (feasibilityGate (policyTestBundle) respond)
      (GateDecision Admitted Feasible))
!(test (feasibilityGate (policyTestBundle) execute-skill)
      (GateDecision Admitted Feasible))

;; The concrete-operation API composes host policy with frame and mode gates.
!(import! &self (library MetaMo applications/omegaclaw_v1/tests/fixtures/typed_policy))
!(test (feasibilityGateForOperation (policyTestBundle) execute-skill
   (typedOperationFixture) (typedScopeFixture Global)
   (typedScopeFixture (FrameTarget "policy-frame")))
   (GateDecision Admitted Feasible))
!(setConstitutionalMode Sleep)
!(test (feasibilityGateForOperation (policyTestBundle) execute-skill
   (typedOperationFixture) (typedScopeFixture Global)
   (typedScopeFixture (FrameTarget "policy-frame")))
   (GateDecision Rejected SleepModeOperationalWork))
!(test (feasibilityGateForOperation (policyTestBundle) execute-skill
   (typedOperationFixture) () (typedScopeFixture (FrameTarget "policy-frame")))
   (GateDecision Rejected InvalidGlobalPolicy))
!(setConstitutionalMode Engaged)
