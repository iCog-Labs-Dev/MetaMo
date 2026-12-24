;; Rumination evidence restructuring: repeated failures of one command for one
;; reason become one cited FailureCause through the real task dispatch path.
!(import! &self fixtures/boundary_loop)
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/tests/fixtures/sleep_replay.pl)
   (replayFixtureEpisode))
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/tests/fixtures/rumination_evidence.pl)
   (evidenceFixtureQueue evidenceFixtureGroups))

;; The FailureCause rows of a completed restructuring, without their commands.
;; Example: one merged cause -> (("FileUnavailable" 2 ("episode-1" "episode-2")))
(= (testCauseRows $result)
    (case $result (
        ((DispatchResult Executed Feasible
            (MaintenanceCompleted evidence-restructuring $_ $_ (FailureCausesRecorded $rows)))
         (map-atom $rows $row (let (FailureCause $_ $reason $count $ids) $row ($reason $count $ids))))
        ($_ $result))))

!(test (boundaryStart) 1)
!(test (boundaryProvision "maintenance-evidence") 1)
!(change-state! &new-msg-flag False)
!(remove-atom &self (ModeTransitionParameters Rumination 1 0 0))
!(add-atom &self (ModeTransitionParameters Rumination 1 20 0))
!(remove-atom &self (ModeTransitionParameters Sleep 1 0 0))
!(add-atom &self (ModeTransitionParameters Sleep 1 20 0))
!(remove-atom &self (ModeTransitionOption urgent-bypass True))
!(add-atom &self (ModeTransitionOption urgent-bypass False))

;; Two failed reads of a.txt, one of b.txt, then a recovery of a.txt.
!(test (replayFixtureEpisode Failure "a.txt" 21) (EpisodeRecorded "episode-1" Failure))
!(test (replayFixtureEpisode Failure "a.txt" 22) (EpisodeRecorded "episode-2" Failure))
!(test (replayFixtureEpisode Failure "b.txt" 23) (EpisodeRecorded "episode-3" Failure))
!(test (replayFixtureEpisode Success "a.txt" 24) (EpisodeRecorded "episode-4" Recovery))

;; Evidence must be two or more distinct failures of one command for one reason.
!(test (evidenceFixtureQueue "cause-x" ("episode-1")) (MaintenanceRejected InvalidBatch))
!(test (evidenceFixtureQueue "cause-x" ("episode-1" "episode-1")) (MaintenanceRejected InvalidBatch))
!(test (evidenceFixtureQueue "cause-x" ("episode-1" "episode-3")) (MaintenanceRejected InvalidBatch))
!(test (evidenceFixtureQueue "cause-x" ("episode-1" "episode-4")) (MaintenanceRejected InvalidBatch))
!(test (evidenceFixtureQueue "cause-x" ("episode-1" "episode-9")) (MaintenanceRejected InvalidBatch))
!(test (evidenceFixtureQueue "cause-1" ("episode-1" "episode-2")) (MaintenanceQueued "cause-1"))
!(test (knownFailureCauses) ())

;; Sleep never selects restructuring, even with work pending.
!(setConstitutionalMode Sleep)
!(test (boundaryCycle evidence-in-sleep) 1)
!(test (selectedHostCommand) ())
!(test (knownFailureCauses) ())

;; Rumination selects and runs it under the task's own policy and ticket.
!(setConstitutionalMode Rumination)
!(test (boundaryCycle evidence-restructuring) 1)
!(test (policyOutputOperation (get-state &last-meta-mo-policy-output)) self-improve)
!(test (selectedHostCommand) (quote (host-maintenance evidence-restructuring)))
!(test (testCauseRows (fullLoopDispatch evidence-1 (coreLoopDispatchBegin) (selectedHostCommand)))
   (("FileUnavailable" 2 ("episode-1" "episode-2"))))
!(test (map-atom (knownFailureCauses) $row (let (FailureCause $_ $reason $count) $row ($reason $count)))
   (("FileUnavailable" 2)))
!(test (car-atom (let (FailureCause $command $_ $_) (car-atom (knownFailureCauses)) $command)) read-file)
!(test (evidenceFixtureQueue "cause-1" ("episode-1" "episode-2")) (MaintenanceDuplicate "cause-1"))

;; New evidence merges into the same cause; already cited episodes count once.
!(test (replayFixtureEpisode Failure "a.txt" 25) (EpisodeRecorded "episode-5" Failure))
!(test (evidenceFixtureQueue "cause-2" ("episode-2" "episode-5")) (MaintenanceQueued "cause-2"))
!(setConstitutionalMode Rumination)
!(test (boundaryCycle evidence-merge) 1)
!(test (selectedHostCommand) (quote (host-maintenance evidence-restructuring)))
!(test (testCauseRows (fullLoopDispatch evidence-2 (coreLoopDispatchBegin) (selectedHostCommand)))
   (("FileUnavailable" 3 ("episode-1" "episode-2" "episode-5"))))
!(test (map-atom (knownFailureCauses) $row (let (FailureCause $_ $reason $count) $row ($reason $count)))
   (("FileUnavailable" 3)))
!(test (commitmentSnapshot) (CommitmentSnapshot "boundary-task" (get-state &cfv2-current-frame-id)
   (let (CommitmentSnapshot $_ $_ $revision $_ $_) (commitmentSnapshot) $revision) Open
   (let (CommitmentSnapshot $_ $_ $_ $_ $summary) (commitmentSnapshot) $summary)))

;; A batch above the eight-item limit records eight causes now and the rest in a later cycle.
!(test (evidenceFixtureGroups "cause-many" 9) (MaintenanceQueued "cause-many"))
!(setConstitutionalMode Rumination)
!(test (boundaryCycle evidence-limit) 1)
!(test (selectedHostCommand) (quote (host-maintenance evidence-restructuring)))
!(test (let (DispatchResult Executed Feasible (MaintenanceCompleted $_ $id $count $_))
   (fullLoopDispatch evidence-limit (coreLoopDispatchBegin) (selectedHostCommand)) ($id $count))
   ("cause-many" 8))
!(test (size-atom (knownFailureCauses)) 9)
;; A fresh ticket in the same cycle cannot obtain another per-cycle allowance.
!(test (let (DispatchResult $status $_ $_)
   (coreDispatchCommand (coreDispatchCapture (AdmissionRequest propose-candidate current-frame self-improve))
      (quote (host-maintenance evidence-restructuring))) $status) Blocked)
!(test (size-atom (knownFailureCauses)) 9)
!(setConstitutionalMode Rumination)
!(test (boundaryCycle evidence-remainder) 1)
!(test (selectedHostCommand) (quote (host-maintenance evidence-restructuring)))
!(test (let (DispatchResult Executed Feasible (MaintenanceCompleted $_ $id $count $_))
   (fullLoopDispatch evidence-remainder (coreLoopDispatchBegin) (selectedHostCommand)) ($id $count))
   ("cause-many" 1))
!(test (size-atom (knownFailureCauses)) 10)
!(test (map-atom (knownFailureCauses) $row (let (FailureCause $_ $_ $count) $row $count))
   (3 2 2 2 2 2 2 2 2 2))
