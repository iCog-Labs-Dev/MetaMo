;; The host modules the offline tests share, in the host's own order. The host
;; package resolves to the configured host root (OmegaClaw-Core by default).
;; Memory is deliberately absent: tests load offline_memory or their own doubles.
!(import! &self (library OmegaClaw-Core src/helper.py))
!(import! &self (library OmegaClaw-Core src/utils))
!(import! &self (library OmegaClaw-Core src/context))
!(import! &self (library OmegaClaw-Core src/skills))
