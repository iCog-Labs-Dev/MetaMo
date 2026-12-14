;; Per-cycle producers queue real work only when a worker is configured, its
;; posture fits and nothing is pending; the queued work then runs normally.
!(import! &self fixtures/boundary_loop)
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/tests/fixtures/sleep_replay.pl)
   (replayFixtureEpisode replayFixtureStore replayFixtureStored))

;; True when exactly one batch was queued; otherwise the results themselves.
;; Example: (testQueuedOne ((MaintenanceQueued "recharge-1"))) -> True
(= (testQueuedOne $results)
    (case $results (
        (((MaintenanceQueued $_)) True)
        ($_ $results))))

;; Nothing is configured, so nothing is produced.
!(commitmentFixtureReset)
!(initContextFrame)
!(fullLoopStartSession)
!(test (py-call (host_mode_fixture.setup)) 1)
!(initializeSelfModel)
!(replaceSelfMetric energy 0.5)
!(test (produceHostMaintenance) ())

;; Idle Sleep with sweeps configured: a depleted self-model produces one recharge.
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
!(change-state! &episode-store replayFixtureStore)
!(test (boundaryCycle producers-idle) 1)
!(test (constitutionalMode) Sleep)
!(test (testQueuedOne (produceHostMaintenance)) True)
;; A pending batch blocks a second one for the same worker.
!(test (produceHostMaintenance) ())
!(test (boundaryCycle producers-recharge) 1)
!(test (selectedHostCommand) (quote (host-maintenance recharge-accounting)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
!(test (let (DispatchResult $status $_ $_)
   (fullLoopDispatch producers-recharge (coreLoopDispatchBegin) (selectedHostCommand)) $status) Executed)
!(test (fetchSelfMetricValue energy) 0.75)

;; A rested self-model produces no recharge; an important episode produces replay.
!(initializeSelfModel)
!(test (produceHostMaintenance) ())
!(test (let (EpisodeRecorded $id Failure) (replayFixtureEpisode Failure "a.txt" 31) True) True)
!(test (testQueuedOne (produceHostMaintenance)) True)
!(test (boundaryCycle producers-replay) 1)
!(test (selectedHostCommand) (quote (host-maintenance episode-replay)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
!(test (let (DispatchResult $status $_ $_)
   (fullLoopDispatch producers-replay (coreLoopDispatchBegin) (selectedHostCommand)) $status) Executed)
!(test (replayFixtureStored) 1)
;; Replayed episodes are not produced again.
!(test (produceHostMaintenance) ())

;; Task Rumination: repeated failures produce evidence once, until a new one arrives.
!(test (boundaryStart) 1)
!(test (boundaryProvision "maintenance-evidence") 1)
!(change-state! &new-msg-flag False)
!(remove-atom &self (ModeTransitionParameters Rumination 1 0 0))
!(add-atom &self (ModeTransitionParameters Rumination 1 20 0))
!(remove-atom &self (ModeTransitionOption urgent-bypass True))
!(add-atom &self (ModeTransitionOption urgent-bypass False))
!(setConstitutionalMode Rumination)
!(test (let (EpisodeRecorded $id Failure) (replayFixtureEpisode Failure "b.txt" 41) True) True)
!(test (produceHostMaintenance) ())
!(test (let (EpisodeRecorded $id Failure) (replayFixtureEpisode Failure "b.txt" 42) True) True)
!(test (testQueuedOne (produceHostMaintenance)) True)
!(test (produceHostMaintenance) ())
!(test (boundaryCycle producers-evidence) 1)
!(test (selectedHostCommand) (quote (host-maintenance evidence-restructuring)))
!(test (let (DispatchResult $status $_ $_)
   (fullLoopDispatch producers-evidence (coreLoopDispatchBegin) (selectedHostCommand)) $status) Executed)
!(test (map-atom (knownFailureCauses) $row (let (FailureCause $_ $reason $count) $row ($reason $count)))
   (("FileUnavailable" 2)))
!(test (produceHostMaintenance) ())
!(test (let (EpisodeRecorded $id Failure) (replayFixtureEpisode Failure "b.txt" 43) True) True)
!(test (testQueuedOne (produceHostMaintenance)) True)
