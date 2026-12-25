;; The Omega modules the offline tests share, in lib_omega's order. Left out:
;; memory (tests load offline_memory or their own doubles), channels (as on Core,
;; offline tests name no transport), the loop, web search, and
;; providers/lib_llm_ext.py, whose module name offline_runtime doubles.
;; The context plugin's frame modules load into &self, as Core's context does.
;; Omega's src package must resolve to the host root before any of it runs.
!(import! &self host_python.py)
!(py-call (host_python.verify_package))
!(import! &self (library Omega src/utils.py))
!(import! &self (library Omega src/utils))
!(import! &self (library Omega src/helper.py))
!(import! &self (library Omega src/config.py))
!(import! &self (library Omega src/config))
!(import! &self (library Omega src/logger.py))
!(import! &self (library Omega src/log))
!(import! &self (library Omega src/plugin.py))
!(import! &self (library Omega src/plugin))
!(import! &self (library Omega src/providers.py))
!(import! &self (library Omega src/providers))
!(import! &self (library Omega profile/policy))
!(import! &self (library Omega src/fileio.py))
!(import! &self (library Omega src/skills))
!(import! &self (library Omega src/context_provider))
;; Omega's plugin loader puts the plugin directory on sys.path; the frame
;; helpers are imported directly here. offline_runtime doubles frame_relation.
!(import! &self (library Omega plugins/context/frame_helpers.py))
!(import! &self (library Omega plugins/context/contextframe))
!(import! &self (library Omega plugins/context/contextframeskill))

;; The context plugin registers its frame skills when it loads.
!(register-context-frame-skills)

;; Configuration comes from this command line, which outranks inherited OMEGA_*
;; variables, so a test never picks up a value from the caller's environment.
!(py-call (config.init_config ("maxFrameHistoryEvents=100")))

!(py-call (host_python.verify_origin))
