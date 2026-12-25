;; Offline checks for the Core fixtures: one loop-hook API, one frame skill list
;; and Core's standalone dispatch.
!(import! &self loop_hooks)
!(import! &self test_frame_skills)

!(test (collapse (coreLoopDispatchBegin)) (LegacyDispatch))

!(test (collapse (getFrameSkillsCompact)) ((send query)))

;; Probes for the host's standalone dispatch: each counts its side effects.
!(bind! &hook-probe-count (new-state 0))

;; Example: (hook-probe) -> True, and &hook-probe-count grows by one.
(= (hook-probe)
   (progn (change-state! &hook-probe-count (+ (get-state &hook-probe-count) 1)) True))

!(bind! &nondet-probe-count (new-state 0))

;; Example: (nondet-probe-step a) -> a, and &nondet-probe-count grows by one.
(= (nondet-probe-step $value)
   (progn (change-state! &nondet-probe-count (+ (get-state &nondet-probe-count) 1)) $value))

;; Example: (nondet-probe) -> a and b, one result per step.
(= (nondet-probe) (superpose ((nondet-probe-step a) (nondet-probe-step b))))

;; Standalone Core delegates through its original dispatcher and runs a
;; nondeterministic command once: only its first result and side effect.
!(test (coreLoopDispatchCommand (coreLoopDispatchBegin) (quote (hook-probe))) True)

!(test (get-state &hook-probe-count) 1)

!(test (collapse (coreLoopDispatchCommand (coreLoopDispatchBegin) (quote (nondet-probe)))) (a))

!(test (get-state &nondet-probe-count) 1)
