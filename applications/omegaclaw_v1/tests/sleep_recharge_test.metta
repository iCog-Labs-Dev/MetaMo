;; Sleep recharge accounting: the depletion/recharge law, its signals, and one
;; bounded recharge through the real frame-less Sleep dispatch path.
!(import! &self fixtures/boundary_loop)
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/tests/fixtures/sleep_recharge.pl)
   (sleepFixtureRecharge))

;; Appraisal contributions of a list of facts.
;; Example: (testTraceOf (fact)) -> that fact's AppraisalContribution rows
(= (testTraceOf $facts)
    (collapse (let* (($fact (superpose $facts)) ($rows (appraiseFactualSignal $fact))) (superpose $rows))))

;; The law: bounded depletion, bounded recharge toward the seed.
!(initializeSelfModel)
!(test (selfModelNeedsRecharge) False)
!(depleteSelfModel)
!(test (fetchSelfMetricValue energy) 0.96)
!(test (fetchSelfMetricValue fatigue) 0.04)
!(test (selfModelNeedsRecharge) True)
!(replaceSelfMetric energy 0.02)
!(replaceSelfMetric fatigue 0.99)
!(depleteSelfModel)
!(test (fetchSelfMetricValue energy) 0)
!(test (fetchSelfMetricValue fatigue) 1)
!(test (selfMetricStepToward 0.5 1.0 0.25) 0.75)
!(test (selfMetricStepToward 0.9 1.0 0.25) 1.0)
!(test (selfMetricStepToward 0.1 0.0 0.25) 0.0)
!(replaceSelfMetric energy 0.5)
!(replaceSelfMetric fatigue 0.75)
!(test (rechargeSelfModel) (RechargeAccounted 0.5 0.75 0.75 0.5))
!(test (rechargeSelfModel) (RechargeAccounted 0.75 1.0 0.5 0.25))
!(test (rechargeSelfModel) (RechargeAccounted 1.0 1.0 0.25 0.0))
!(test (selfModelNeedsRecharge) False)

;; Only cycles with an observed task outcome deplete.
!(initializeSelfModel)
!(updateSelfModel False False)
!(test (fetchSelfMetricValue energy) 1.0)
!(updateSelfModel True False)
!(test (fetchSelfMetricValue energy) 0.96)
!(updateSelfModel False True)
!(test (fetchSelfMetricValue fatigue) 0.08)

;; Observable effect: low energy and high fatigue lower opportunity and novelty.
!(commitmentFixtureReset)
!(initContextFrame)
!(fullLoopStartSession)
!(test (py-call (host_mode_fixture.setup)) 1)
!(test (produceSelfModelSignalFacts ()) ())
!(initializeSelfModel)
!(test (boundaryCycle sleep-rested) 1)
!(test (signalTrueIn (produceSelfModelSignalFacts (get-state &active-frame-bundle)) low-energy) False)
!(replaceSelfMetric energy 0.2)
!(replaceSelfMetric fatigue 0.8)
!(test (signalTrueIn (produceSelfModelSignalFacts (get-state &active-frame-bundle)) low-energy) True)
!(test (signalTrueIn (produceSelfModelSignalFacts (get-state &active-frame-bundle)) high-fatigue) True)
;; Dimensions clamp at zero, so fatigue dampens novelty a message would raise.
!(bind! &tired (new-state (produceSelfModelSignalFacts (get-state &active-frame-bundle))))
!(bind! &novel (new-state (signalBoolean message-differs-from-task True
   (signalProvenanceIn (get-state &tired) high-fatigue))))
!(test (> (appraisalDimensionFromTrace novelty (testTraceOf ((get-state &novel)))) 0.2) True)
!(test (< (appraisalDimensionFromTrace novelty
   (testTraceOf (cons-atom (get-state &novel) (get-state &tired)))) 0.01) True)
!(test (appraisalDimensionFromTrace opportunity (testTraceOf (get-state &tired))) 0.0)

;; One recharge through Sleep: queued work, admitted ticket, real dispatch.
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
!(replaceSelfMetric energy 0.5)
!(replaceSelfMetric fatigue 0.75)
!(test (sleepFixtureRecharge "recharge-1" 1) (MaintenanceQueued "recharge-1"))
!(test (sleepFixtureRecharge "recharge-1" 1) (MaintenanceQueued "recharge-1"))
!(test (sleepFixtureRecharge "recharge-2" 2) (MaintenanceRejected PendingBatch))
!(test (boundaryCycle sleep-recharge) 1)
!(test (constitutionalMode) Sleep)
!(test (selectedHostCommand) (quote (host-maintenance recharge-accounting)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
!(test (fullLoopDispatch sleep-recharge (coreLoopDispatchBegin) (selectedHostCommand))
   (DispatchResult Executed Feasible
      (MaintenanceCompleted recharge-accounting "recharge-1" 1 (RechargeAccounted 0.5 0.75 0.75 0.5))))
!(test (fetchSelfMetricValue energy) 0.75)
!(test (fetchSelfMetricValue fatigue) 0.5)
!(test (get-state &cfv2-current-frame-id) ())
!(test (commitmentSnapshot) NoCommitment)
;; Duplicate delivery after completion changes nothing.
!(test (sleepFixtureRecharge "recharge-1" 1) (MaintenanceDuplicate "recharge-1"))
