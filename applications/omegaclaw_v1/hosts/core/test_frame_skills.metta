;; Core defines no getFrameSkillsCompact; offline tests share this frame skill
;; list, which their scenarios expect.
;; Example: (getFrameSkillsCompact) -> (send query)
(= (getFrameSkillsCompact) (send query))
