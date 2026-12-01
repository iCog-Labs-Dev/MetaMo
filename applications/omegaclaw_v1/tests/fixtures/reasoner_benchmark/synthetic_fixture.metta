;; Simulated services, real candidate selection, policy, accounting, tickets and callbacks.
!(import! &self read_fixture)
!(import! &self synthetic_world.py)
!(import! &self synthetic_learning.py)
!(import_prolog_functions_from_file
    (library MetaMo applications/omegaclaw_v1/tests/fixtures/reasoner_benchmark/synthetic_fixture.pl)
    (benchmarkSyntheticInstall benchmarkSyntheticRestore))

;; Example: common fixture policy offers four same-class actions with equal native preferences.
(= (benchmarkSyntheticCandidates) (retrieve-memory search-knowledge learn background-work))

;; Example: remove only selected fixture registry rows, leaving all production definitions untouched.
(= (benchmarkSyntheticRemove $rows)
    (map-atom $rows $row (if (tpContains (benchmarkSyntheticCandidates) (index-atom $row 1))
        (remove-atom &self $row) True)))

;; Example: all configurations use identical initial eligibility, class, alignment and risk data.
(= (benchmarkSyntheticRegistry)
    (progn
        (benchmarkSyntheticRemove (collapse (match &self (CandidateSpec $a $b) (CandidateSpec $a $b))))
        (benchmarkSyntheticRemove (collapse (match &self (CandidateCondition $a $b $c $d) (CandidateCondition $a $b $c $d))))
        (benchmarkSyntheticRemove (collapse (match &self (CandidateConditionAny $a $b $c $d) (CandidateConditionAny $a $b $c $d))))
        (benchmarkSyntheticRemove (collapse (match &self (CandidateSchedulingPriority $a $b) (CandidateSchedulingPriority $a $b))))
        (benchmarkSyntheticRemove (collapse (match &self (CandidateGoalAlignment $a $b $c) (CandidateGoalAlignment $a $b $c))))
        (benchmarkSyntheticRemove (collapse (match &self (CandidateRiskFactor $a $b) (CandidateRiskFactor $a $b))))
        (benchmarkSyntheticRemove (collapse (match &self (CandidateDeltaG $a $b $c) (CandidateDeltaG $a $b $c))))
        (map-atom (benchmarkSyntheticCandidates) $candidate
            (progn
                (add-atom &self (CandidateSpec $candidate knowledge))
                (add-atom &self (CandidateCondition $candidate task-active _ _))
                (add-atom &self (CandidateSchedulingPriority $candidate Orienting))
                (add-atom &self (CandidateGoalAlignment $candidate clarity 0.5))
                (add-atom &self (CandidateRiskFactor $candidate 0.05))))
        1))

;; Example: this starts one process/session; explicit later replacements preserve the global budget.
(= (benchmarkSyntheticSetup $input $policy)
    (progn (benchmarkSetup $input $policy) (benchmarkSyntheticRegistry) 1))

;; Example: each decision is a newly admitted task, not a fabricated recovery from an old failure.
(= (benchmarkSyntheticBeforeCycle $cycle $id)
    (progn
        (py-call (benchmark_world.synthetic_cycle $cycle))
        (change-state! &new-msg-flag False)
        (change-state! &lastresults "")
        (change-state! &error "")
        (if (== $id "disabled") 1 (eval (benchmarkSyntheticActivate $id $cycle)))
        1))
