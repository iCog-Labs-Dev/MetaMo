!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_helpers.py))

;; Optional runtime calls are active only for an explicit startup selection.
;; Example: no reasoner argument or reasoner=disabled performs no adapter call.
(= (optionalHostReasoner $stage $payload)
   (case (collapse (argk "reasoner")) (
      (() True)
      ((disabled) True)
      (($_adapter) (catch (eval (hostReasonerRuntime $stage (quote $payload)))))
      ($_ True)
   ))
)


;; Construct the MetaMo bimonad from the OmegaClaw appraisal and decision
;; implementations plus the shared stability controls.
(= (omegaclawBimonad)
   (omegaclawBimonadWithDecision (omegaclawDecision)))

(= (omegaclawBimonadWithDecision $decision)
   (metaMoPseudoBimonad
      (omegaclawAppraisal)
      $decision
      applyHomeostaticDamping
      raiseBoundaryCaution
      projectToSafeRegion
      checkContractiveUpdateLaw
      isInSafeRegion))


;; Last-cycle diagnostics survive signal cleanup; no dispatch authority.
(= (lastModeObservation) (get-state &last-mode-observation))

;; Run one motivational cycle and return the decision injected into the LLM.
(= (motivationContextBlock)
   (let* (
      ($_ (ensureMotivationRestored))
      ;; Host bookkeeping completes before the single snapshot is published.
      ;; Keep this same bundle through signals, selection, and directives.
      ($bundle (prepareTaskStateForMetaMo))
   )
      (motivationContextBlockForBundle $bundle)))

;; Consume one already-published snapshot throughout the motivational cycle.
;; Only the entry point above performs host bookkeeping and snapshot capture.
(= (motivationContextBlockForBundle $bundle)
   (let* (
      ($traceBefore (motivosToMetamoState))
      ($traceSelfBefore (getSelfModel))
      ($_ (resetCycleSelectionTrace))
      ($_ (optionalHostReasoner CycleBegin (get-state &operation-context)))
      ($_ (eval (refreshSignals $bundle)))
      ($modeBefore (modeTransitionStateForCurrent (constitutionalMode)))
      ($_ (optionalHostReasoner ModeCollect $bundle))
      ($modeEvidence (modeEvaluationForContext $modeBefore (getSignals)
         (!= (frameBundleCurrentId $bundle) ())))
      ($_ (eval (refreshConstitutionalMode $bundle)))
      ($_ (change-state! &last-mode-observation
         (ModeObservation (get-state &operation-context)
            (frameBundleCurrentId $bundle) (getSignals)
            $modeBefore (modeTransitionState) $modeEvidence)))
      ($_ (optionalHostReasoner ModeObserved (lastModeObservation)))
      ($_ (change-state! &selected-host-operation ()))
      ($operationRows (captureCandidateOperations $bundle))
      ($_ (eval (clearSpace &appraisal-space)))
      ($_ (eval (computeAllDimensions)))

      ($currentMetaMoState (eval (motivosToMetamoState)))
      ($stimulus (eval (appraisalToStimulus)))

      ($_ (generateCandidates $bundle))
      ($actions (if (signalCycleReady) (eval (candidatesToActions)) ()))
      ;; Hard feasibility is complete before the MetaMo decision/mode step.
      ((CandidatePruning (admitted $baseActions) (rejected $rejections))
         (pruneActionsForBundle $bundle $actions))
      ($_ (recordCandidateRejections $rejections))
      ((CandidatePruning (admitted $admittedActions) (rejected $operationRejections))
         (admitCapturedOperations $bundle $baseActions $operationRows))
      ($_ (recordCandidateRejections $operationRejections))
      ($_ (change-state! &operation-admitted-actions $admittedActions))
      ($_ (optionalHostReasoner Collect (quote ($bundle $admittedActions))))
      ($candidatePool (case (optionalHostReasoner Admit
            (quote ($bundle $operationRows $currentMetaMoState $admittedActions))) (
          ((ReasonerAdmittedActions $pool) $pool)
          ($_ $admittedActions))))
      ;; Scheduling precedence is separate from admission, numeric score,
      ;; constitutional posture, and ContextFrames Fast/Slow execution mode.
      ($scheduledActions (scheduleAdmittedActions (getSignals) $candidatePool))
      ($_ (captureSchedulingTrace $candidatePool $scheduledActions))
      ($_ (optionalHostReasoner PrepareInfluence (quote ($bundle $scheduledActions))))
      ($sysStates
         (cons-atom (subsystemState omegaclaw $currentMetaMoState) ()))
      ($cycleResult
         (runMetaMoCycleDefault
            (omegaclawBimonadWithDecision (omegaclawDecisionForBundle $bundle))
            $sysStates $stimulus $scheduledActions () ()))

      ($finalAction (cycleFinalAction $cycleResult))
      ($nextSysStates (cycleNextStates $cycleResult))
      ($rawNextState (findSubsystemState omegaclaw $nextSysStates))
      ;; Single cycle owner of motivational decay, in every posture.
      ($nextState (eval (decayMetamoState $rawNextState)))
      ($_ (eval (writeBackMetamoState $nextState)))

      ($score (omegaclawSelectionScoreForBundle $bundle $nextState $finalAction))
      ($decisionResult
         (eval (metamoActionToDecision $finalAction $score)))
      ((decision $selectedCandidate $_mode $_directive $_score)
         $decisionResult)
      ($_ (retainSelectedOperation $selectedCandidate $operationRows))
      ($_ (optionalHostReasoner Decision (get-state &selected-operation-decision)))
      ;; Expose only the bounded policy contract to the scheduler/reasoner.
      ($policyOutput
         (metaMoPolicyOutput $bundle $selectedCandidate $score))
      ($_ (change-state! &last-meta-mo-policy-output $policyOutput))
      ($attentionDirective
         (schedulerAttentionDirective $bundle $policyOutput))
      ($_ (change-state! &last-attention-directive $attentionDirective))
      ;; Review waiting live frames once per scheduling cycle, independently
      ;; of action priority. This never switches frames or admits execution.
      ($_ (refreshFrameResurfacing $bundle $selectedCandidate))

      ($_ (advanceAutonomyPhaseForBundle $bundle $selectedCandidate))
      ($_ (change-state! &last-motivation-decision $decisionResult))
      ($_ (updateSelfModel (hasErrors) (hasResults)))
      ;; Single cycle owner of homeostatic correction, after self-model feedback.
      ($_ (runHomeostasis))
      ($_ (maybeSaveMotivationalState))
      ($_ (captureCycleTrace $bundle $traceBefore $traceSelfBefore))
      ($_ (collapse (clearSignals)))
      ($_ (flushMetaMoTrace))
   )
      $policyOutput))


;; Map the selected candidate to an imperative instruction for the LLM.
(= (candidateInstruction $candidate)
   (case $candidate (
      (respond
         "REQUIRED: Respond to the user now. Your primary output MUST include a send command. Base completion and status claims only on LAST_SKILL_USE_RESULTS. If it already answers the user's question, send that result and do not rerun tools. When the user requests only the tool result, relay only the observed result without adding claims from HISTORY or assumptions.")
      (retrieve-memory
         "REQUIRED: Query long-term memory before responding. Your primary output MUST include a query command.")
      (search-knowledge
         "REQUIRED: Search for relevant knowledge before responding. Your primary output MUST include a search or query command.")
      (execute-skill
         "REQUIRED: Execute the requested skill or task now. If the user requested multiple executable steps, include the next pending skill command instead of only reporting progress. Include send only for truthful status or already-observed results; never invent command output.")
      (learn
         "REQUIRED: Capture and store new knowledge this cycle. Your primary output MUST include a remember command.")
      (self-improve
         "REQUIRED: Reflect on recent failures and update your approach. Consider using remember to store the lesson.")
      (background-work
         "REQUIRED: Execute exactly one safe read-only background step from the active internal plan. Do not send. Prefer read-file, query, or a read-only shell inspection such as pwd, ls, find, rg, grep, wc, head, tail, or git status/log/diff/show. Do not write files.")
      (recall-goals
         "REQUIRED: Query long-term memory for current goals or active-goal context. Do not send this cycle.")
      (invent-goal
         "REQUIRED: Create one bounded non-duplicate active-goal proposal. Use pin or remember. Do not send this cycle.")
      (plan-goal
         "REQUIRED: Convert the active internal goal and latest results into one concrete next background step. Use pin or remember. Do not send this cycle.")
      (repair-failure
         "REQUIRED: Repair the previous failed command or formatting issue now. If the failed command was send, output one corrected send. If it was a file command, output the smallest corrective read-file, write-file, or append-file. Do not merely say you will fix it.")
      (defer
         "REQUIRED: Do not take irreversible action this cycle. Verify the situation first before acting.")
      (verify-frame-state
         "REQUIRED: Verify the current frame-state relation before taking any action. Compare the source and target frame state, then publish confirmed, refuted, or unresolved evidence. Do not merge, rewrite, switch, or execute against the frames in this cycle.")
      (ask-clarification
         "REQUIRED: Ask the user a clarifying question. Your primary output MUST include a send command with a question.")
      (none
         "REQUIRED: No user-facing task is active. Work silently or output an empty command list: ().")
      ($_
         "REQUIRED: Act according to your current motivational state and the STEP_POLICY above.")
   )))

(= (directiveGuidance $directive)
   (let $result
         (collapse (match &self (DirectiveText $directive $text) $text))
      (if (== $result ()) "" (car-atom $result))))


;; Build the standard OmegaClaw prompt with the current MetaMo decision.
(= (getContext) (metaMoContext))

(= (metaMoContext)
   (let* (
      ($policyOutput (motivationContextBlock))
      ($bundle (activeFrameBundle))
      ($selectedCandidate (policyOutputOperation $policyOutput))
      ($operationMapping (operationDirectiveForCandidate $selectedCandidate))
      (($policyMode $directive)
         (if (== $operationMapping ())
             (execute execute)
             $operationMapping))
      ($guidance (directiveGuidance $directive))
      ($instruction
         (if (== (get-state &operation-provider) ())
             (candidateInstruction $selectedCandidate)
             "REQUIRED: Output exactly SELECTED_HOST_COMMAND as a single command line, without an outer list. If it is empty, output (). Do not substitute commands or arguments."))
      ($activeTask (frameRuntimeActiveTask $bundle))
      ($autonomyPhase (autonomyPhaseForCandidate $selectedCandidate))
      ($nextAutonomyPhase (get-state &autonomy-phase))
      ($autonomyActionCount (get-state &autonomy-action-count))
      ($taskExecutionObserved (frameRuntimeExecutionObserved $bundle))
      ($runtimeContext (py-call (host_helpers.runtime_context)))
   )
   (eval (string-safe
      (eval (py-str (
         "PROMPT: " (eval (getPrompt))
         " SKILLS: " (eval (getSkills))
         " OUTPUT_FORMAT: Output one MeTTa command expression per line, without an outer list. Core wraps these lines into a command list."
         " Example - one command:"
         " (send \"message\")"
         " For no action, output ()."
         " Do not output Markdown fences or conversational text outside the command."
         " IMPORTANT: For code passed as a string argument, prefer single-quoted Python strings inside the code. Avoid quote characters that can terminate the surrounding MeTTa string."
         " LAST_SKILL_USE_RESULTS: "
            (eval (last_chars (frameRuntimeResults $bundle) (maxFeedback)))
         " HISTORY: " (eval (frameBundleCurrentHistory $bundle))
         " ACTIVE_TASK: " (eval (string-safe $activeTask))
         " TASK_EXECUTION_OBSERVED: "
            (eval (string-safe (repr $taskExecutionObserved)))
         " AUTONOMY_PHASE: "
            (eval (string-safe (repr $autonomyPhase)))
         " AUTONOMY_NEXT_PHASE: "
            (eval (string-safe (repr $nextAutonomyPhase)))
         " AUTONOMY_ACTION_COUNT: "
            (eval (string-safe (repr $autonomyActionCount)))
         " RUNTIME_CONTEXT: " (eval (string-safe $runtimeContext))
         " FILE_PATH_POLICY: Relative file paths used by file skills resolve against RUNTIME_CONTEXT working_directory."
         " TIME: " (eval (get_time_as_string))
         " STEP_POLICY: " $guidance
         " CONSTITUTIONAL_MODE: " (eval (constitutionalMode))
         " MOTIVATION_INSTRUCTION: " $instruction
         " SELECTED_HOST_COMMAND: " (eval (repr (selectedHostCommand)))
         " When SELECTED_HOST_COMMAND is nonempty, output exactly that command on one line without an outer list. Other commands are rejected."
         " META_MO_POLICY_OUTPUT: "
            (eval (string-safe (repr (get-state &last-meta-mo-policy-output))))
         " FRAME_REVIEW_HINTS: " (eval (string-safe (repr (lastFrameReviews))))
         " Frame review hints are advisory only. They do not authorize execution, unblock work, or override the selected action or dispatch policy."
         " KNOWN_FAILURE_CAUSES: " (eval (string-safe (repr (knownFailureCauses))))
         " Known failure causes list commands that already failed repeatedly for the same reason in this session. Do not repeat them unchanged."
      )))))))


;; Initialize all motivational spaces from the registry defaults.
(= (initOmegaClawMotivation)
   (case (selfModelDefaults) (
      ((SelfModelDefaults $_defaults)
   (let* (
      ($_ (resetMetaMoTrace))
      ($_ (setConstitutionalMode (constitutionalModeDefault)))
      ($_ (clearSpace &goal-space))
      ($_ (collapse
             (let* (
                (($name $baseline)
                   (match &self (GoalSpec $name $baseline)
                                ($name $baseline)))
             )
                (add-atom &goal-space (goal $name $baseline)))))
      ($_ (collapse
             (let* (
                (($name $weight)
                   (match &self (AntiGoalSpec $name $weight)
                                ($name $weight)))
             )
                (add-atom &goal-space (anti-goal $name $weight)))))

      ($_ (clearSpace &motivation-space))
      ($_ (collapse
             (let* (
                (($name $baseline)
                   (match &self (ModulatorSpec $name $baseline)
                                ($name $baseline)))
             )
                (add-atom &motivation-space
                   (modulator $name $baseline)))))
      ($_ (collapse
             (let* (
                (($name $baseline)
                   (match &self (MotiveSpec $name $baseline)
                                ($name $baseline)))
             )
                (add-atom &motivation-space (motive $name $baseline)))))
      ($_ (add-atom &motivation-space (mode orient)))

      ($_ (initializeSelfModel))
      ($_ (change-state! &last-homeostatic-corrections ()))
   )
      (println! "OmegaClaw Motivation Initialized via MetaMo Adapter")))
      ($rejection $rejection))))


;; Initialize the motivational runtime, then start the OmegaClaw loop.
(= (motivatedOmegaclaw)
   (case (selfModelDefaults) (
      ((SelfModelDefaults $_defaults)
   (let* (
      ($_ (initOperationSession))
      ($_ (initOmegaClawMotivation))
      ($_ (resetFrameResurfacing))
      ($_ (collapse (clearSignals)))
      ($_ (change-state! &new-msg-flag False))
      ($_ (change-state! &last-results-seen ""))
      ($_ (change-state! &last-meta-mo-policy-output
              (legacyStartupPolicyOutput (constitutionalModeDefault))))
      ($_ (change-state! &last-attention-directive
              (legacyStartupAttentionDirective)))
      ($_ (change-state! &active-task ""))
      ($_ (change-state! &task-open False))
      ($_ (change-state! &task-execution-observed ""))
      ($_ (change-state! &autonomy-phase recall))
      ($_ (change-state! &autonomy-action-count 0))
      ($_ (change-state! &motivation-restored False))
      ($_ (change-state! &motivation-save-countdown
              (persistenceInterval)))
   )
      (eval (omegaclaw))))
      ($rejection $rejection))))
