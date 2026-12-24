;; Offline services for tests: blocks network and optional service imports,
;; doubles the provider and relation services, and fixes the provider
;; configuration. Each value is defined here once. The host declares these as
;; (empty) in its loop and memory modules, which the shared fixtures do not load;
;; a test that loads the host loop still gets only this value.
!(import! &self offline_services/offline_guard.py)
!(py-call (offline_guard.install))
!(import! &self offline_services/frame_relation.py)
!(import! &self offline_services/lib_llm_ext.py)

;; Example: (provider) -> "Offline"
(= (provider) "Offline")

;; Example: (embeddingprovider) -> "Offline"
(= (embeddingprovider) "Offline")

;; Example: (maxOutputToken) -> 256
(= (maxOutputToken) 256)

;; Example: (wakeupInterval) -> 1
(= (wakeupInterval) 1)
