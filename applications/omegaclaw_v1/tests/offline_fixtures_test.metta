;; The shared offline fixtures: every doubled function has exactly one definition.
!(import! &self (library lib_import))
!(import! &self fixtures/offline_runtime)
!(import! &self fixtures/offline_memory)
!(import! &self fixtures/host_set)

;; The host's memory module is absent, so calling the doubles below cannot reach
;; a real memory store. The check reads the symbol without calling it: a defined
;; function is Grounded, an undefined one is a plain Symbol.
!(test (get-metatype getHistory) Symbol)

!(test (collapse (remember "note")) (True))

!(test (collapse (query "key")) (""))

!(test (collapse (provider)) ("Offline"))

!(test (collapse (embeddingprovider)) ("Offline"))

!(test (collapse (maxOutputToken)) (256))

!(test (collapse (wakeupInterval)) (1))

;; Host-specific fixtures: the loop-hook API, the frame skill list and, on Omega,
;; the Python origin and pinned configuration.
!(import! &self (library MetaMoHost test_host_checks))
