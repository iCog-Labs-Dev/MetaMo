;; MetaMo's ticketed dispatch: capture a ticket against a policy snapshot, then
;; check and invoke each command under one ledger and mutex. Importing this
;; module neither activates host dispatch nor changes the host loop; host
;; dispatch configures it (initMetaMoDispatch) and installs the loop callbacks.
;; Example: (coreDispatchBegin) -> LegacyDispatch until host dispatch is configured.
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/ticket_dispatch.pl)
   (coreDispatchCapture coreDispatchBegin coreDispatch coreDispatchCommand))
