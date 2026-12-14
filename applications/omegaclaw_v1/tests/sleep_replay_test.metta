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
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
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
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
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

;; A failing store changes nothing: the episode stays unreplayed and the work held.
!(test (replayFixtureEpisode Failure "c.txt" 14) (EpisodeRecorded "episode-4" Failure))
!(change-state! &episode-store replayFixtureFailingStore)
!(test (replayFixtureQueue "replay-3" ("episode-4")) (MaintenanceQueued "replay-3"))
!(test (boundaryCycle sleep-replay-failure) 1)
!(test (selectedHostCommand) (quote (host-maintenance episode-replay)))
!(test (py-call (host_mode_fixture.provision_idle "sweeps")) 1)
!(test (fullLoopDispatch sleep-replay-failure (coreLoopDispatchBegin) (selectedHostCommand))
   (DispatchResult Unobserved ExecutionUncertain none))
!(test (replayFixtureStored) 2)
