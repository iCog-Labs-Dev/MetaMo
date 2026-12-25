;; The host modules the offline tests share, in the host's own order and without
;; memory: tests load offline_memory or their own doubles. MetaMoHost resolves to
;; hosts/core or hosts/omega for the configured host root.
!(import! &self (library MetaMoHost test_host_set))
