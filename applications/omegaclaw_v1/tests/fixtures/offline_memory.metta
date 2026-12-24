;; Long-term memory doubles, loaded instead of the host's memory module: nothing
;; is stored and queries find nothing. A test that needs recording memory
;; defines its own pair and does not load this module, never both.

;; Example: (remember "note") -> True
(= (remember $payload) True)

;; Example: (query "key") -> ""
(= (query $key) "")
