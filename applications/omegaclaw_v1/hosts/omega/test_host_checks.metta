;; Offline checks for the Omega fixtures: one loop-hook API, one frame skill
;; list, Omega's Python from the host root, pinned configuration and Omega's
;; standalone dispatch.
!(import! &self loop_hooks)
!(import! &self test_frame_skills)

!(test (collapse (coreLoopDispatchBegin)) (LegacyDispatch))

;; The context plugin's one definition returns the registered skills, including
;; the context-frame skills the plugin registers at load.
!(test (== (collapse (getFrameSkillsCompact)) (collapse (getSkills))) True)

!(test (size-atom (collapse (getFrameSkillsCompact))) 1)

!(test (size-atom (collapse (match &self (dynamic-skill show-current-frame $info) $info))) 1)

;; Janus returns the Python string as an atom.
!(test (py-call (host_python.verify_package)) verified)

!(test (py-call (host_python.verify_origin)) verified)

;; Frame initialization configures maxFrameHistoryEvents on every call.
!(initContextFrame)
!(initContextFrame)
!(test (collapse (maxFrameHistoryEvents)) (100))

;; No channels module: (commchannel) stays unevaluated, as on Core.
!(test (get-metatype commchannel) Symbol)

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

;; Standalone Omega collects every result of a command, as its loop always did.
!(test (coreLoopDispatchCommand (coreLoopDispatchBegin) (quote (hook-probe))) (True))

!(test (get-state &hook-probe-count) 1)

!(test (coreLoopDispatchCommand (coreLoopDispatchBegin) (quote (nondet-probe))) (a b))

!(test (get-state &nondet-probe-count) 2)
