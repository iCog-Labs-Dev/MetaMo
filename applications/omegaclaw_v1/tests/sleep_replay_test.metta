;; Sleep episode replay: the bounded episode log, queue validation, and replay
;; through the real frame-less Sleep dispatch path into a local memory store.
!(import! &self fixtures/boundary_loop)
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/tests/fixtures/sleep_replay.pl)
   (replayFixtureEpisode replayFixtureMaintenanceEpisode replayFixtureQueue replayFixtureStore
    replayFixtureStored replayFixtureStoredText replayFixtureFailingStore))

!(commitmentFixtureReset)
!(initContextFrame)
!(fullLoopStartSession)
!(test (py-call (host_mode_fixture.setup)) 1)
!(test (py-call (host_mode_fixture.provision_idle "sweeps-larger")) 1)
!(change-state! &episode-store replayFixtureStore)

;; Importance: a failure, the success right after it, then a routine success.
!(test (replayFixtureEpisode Failure "a.txt" 11) (EpisodeRecorded "episode-1" Failure))
!(test (replayFixtureEpisode Success "a.txt" 12) (EpisodeRecorded "episode-2" Recovery))
!(test (replayFixtureEpisode Success "b.txt" 13) (EpisodeRecorded "episode-3" Routine))
!(test (replayFixtureMaintenanceEpisode) EpisodeIgnored)

;; Only important, known, unreplayed episodes can be queued.
!(test (replayFixtureQueue "replay-x" ("episode-3")) (MaintenanceRejected InvalidBatch))
!(test (replayFixtureQueue "replay-x" ("episode-9")) (MaintenanceRejected InvalidBatch))
!(test (replayFixtureQueue "replay-x" ("episode-1" "episode-1")) (MaintenanceRejected InvalidBatch))
!(test (replayFixtureQueue "replay-1" ("episode-1" "episode-2")) (MaintenanceQueued "replay-1"))

;; Replay through Sleep stores one summary per episode with its source ticket.
!(test (boundaryCycle sleep-replay) 1)
!(test (constitutionalMode) Sleep)
!(test (selectedHostCommand) (quote (host-maintenance episode-replay)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps-larger")) 1)
!(test (fullLoopDispatch sleep-replay (coreLoopDispatchBegin) (selectedHostCommand))
   (DispatchResult Executed Feasible
      (MaintenanceCompleted episode-replay "replay-1" 2
         (EpisodesReplayed ((ReplayedEpisode "episode-1" 11 "record-1")
                            (ReplayedEpisode "episode-2" 12 "record-2"))))))
!(test (replayFixtureStored) 2)
!(test (replayFixtureStoredText "record-1")
   "Episode episode-1 (Failure): (read-file \"a.txt\") ended Failure; detail \"FileUnavailable\"; source ticket 11")
!(test (get-state &cfv2-current-frame-id) ())
!(test (commitmentSnapshot) NoCommitment)

;; A replayed episode is never replayed again.
!(test (replayFixtureQueue "replay-2" ("episode-1")) (MaintenanceRejected InvalidBatch))
!(test (replayFixtureQueue "replay-1" ("episode-1" "episode-2")) (MaintenanceDuplicate "replay-1"))

;; A batch above the two-item limit replays two now and keeps the rest for a later
;; cycle. The session budget is 10 commands, so only the item limit applies.
!(test (replayFixtureEpisode Failure "d.txt" 15) (EpisodeRecorded "episode-4" Failure))
!(test (replayFixtureEpisode Failure "e.txt" 16) (EpisodeRecorded "episode-5" Failure))
!(test (replayFixtureEpisode Failure "f.txt" 17) (EpisodeRecorded "episode-6" Failure))
!(test (replayFixtureQueue "replay-4" ("episode-4" "episode-5" "episode-6")) (MaintenanceQueued "replay-4"))
!(test (boundaryCycle sleep-replay-limit) 1)
!(test (selectedHostCommand) (quote (host-maintenance episode-replay)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps-larger")) 1)
!(test (fullLoopDispatch sleep-replay-limit (coreLoopDispatchBegin) (selectedHostCommand))
   (DispatchResult Executed Feasible
      (MaintenanceCompleted episode-replay "replay-4" 2
         (EpisodesReplayed ((ReplayedEpisode "episode-4" 15 "record-3")
                            (ReplayedEpisode "episode-5" 16 "record-4"))))))
!(test (replayFixtureStored) 4)
;; A fresh ticket in the same cycle cannot obtain another per-cycle allowance.
!(test (let (DispatchResult $status $_ $_)
   (coreDispatchCommand (coreDispatchCapture (AdmissionRequest propose-candidate current-frame defer))
      (quote (host-maintenance episode-replay))) $status) Blocked)
!(test (replayFixtureStored) 4)
!(test (boundaryCycle sleep-replay-remainder) 1)
!(test (selectedHostCommand) (quote (host-maintenance episode-replay)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps-larger")) 1)
!(test (fullLoopDispatch sleep-replay-remainder (coreLoopDispatchBegin) (selectedHostCommand))
   (DispatchResult Executed Feasible
      (MaintenanceCompleted episode-replay "replay-4" 1
         (EpisodesReplayed ((ReplayedEpisode "episode-6" 17 "record-5"))))))
!(test (replayFixtureStored) 5)
!(test (replayFixtureQueue "replay-4" ("episode-4" "episode-5" "episode-6")) (MaintenanceDuplicate "replay-4"))

;; A failing store changes nothing: the episode stays unreplayed and the work held.
!(test (replayFixtureEpisode Failure "c.txt" 14) (EpisodeRecorded "episode-7" Failure))
!(change-state! &episode-store replayFixtureFailingStore)
!(test (replayFixtureQueue "replay-3" ("episode-7")) (MaintenanceQueued "replay-3"))
!(test (boundaryCycle sleep-replay-failure) 1)
!(test (selectedHostCommand) (quote (host-maintenance episode-replay)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps-larger")) 1)
!(test (fullLoopDispatch sleep-replay-failure (coreLoopDispatchBegin) (selectedHostCommand))
   (DispatchResult Unobserved ExecutionUncertain none))
!(test (replayFixtureStored) 5)
