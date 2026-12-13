;; Host-owned message routing. No permission, completion, or planning authority.
;; Python parses text; the locked transactions are Prolog functions called
;; directly from here. Import them before any caller is compiled.
!(import! &self (library MetaMo applications/omegaclaw_v1/host/host_ingress.py))
!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/host/host_ingress.pl)
   (hostIngressRoute hostIngressCorrect hostApplyTransition hostIngressMutate))
!(bind! &last-host-input (new-state ()))
!(bind! &last-host-followup (new-state ()))
!(bind! &last-host-replacement (new-state ()))

;; Example: a Held parse result is returned unchanged; parsed input is routed.
(= (hostIngressParsed $parsed)
    (case $parsed
        (
            ((ParsedInput $kind $message $transport)
                (hostIngressRoute $kind $message $transport))
            ($_ $parsed)
        )
    )
)

;; Example: an unparseable change is Held; a parsed one is applied under the lock.
(= (hostIngressTransition $decision $kind $change)
    (case $change
        (
            ((HostInput Held $reason) $change)
            ($_ (hostApplyTransition $decision $kind $change))
        )
    )
)

;; Example: (hostIngressCorrection decision "correction: {...}") correlates a parsed
;; correction with its still-current commitment.
(= (hostIngressCorrection $decision $message)
    (case (sread (py-call (host_ingress.correction_request $message)))
        (
            ((CorrectionRequest $target $path)
                (hostIngressCorrect $decision $target $path))
            ($held $held)
        )
    )
)

;; Example: a blocked frame stays blocked even when the message says follow-up.
(= (hostIngressFrameDecision $id $frame $revision)
    (case (get-state &cfv2-current-status)
        (
            (Active (HostInput FollowUp $id $frame $revision))
            (Focused (HostInput FollowUp $id $frame $revision))
            ($_ (HostInput Held InactiveFrame))
        )
    )
)

;; Example: an explicit follow-up is accepted only for the focused open owner.
(= (hostIngressOpenDecision $kind $id $frame $revision)
    (case ($kind (== $frame (get-state &cfv2-current-frame-id)))
        (
            ((FollowUp True)
                (hostIngressFrameDecision $id $frame $revision))
            ((FollowUp False) (HostInput Held FrameMismatch))
            ((Cancel True) (HostInput Cancel $id $frame $revision))
            ((Cancel False) (HostInput Held FrameMismatch))
            ((Replace True) (HostInput Replace $id $frame $revision))
            ((Replace False) (HostInput Held FrameMismatch))
            ((Correction True) (HostInput Correction $id $frame $revision))
            ((Correction False) (HostInput Held FrameMismatch))
            ($_ (HostInput Held ExplicitFollowupRequired))
        )
    )
)

;; Example: unmarked input with no open commitment uses normal Core admission.
(= (hostIngressUnownedDecision $kind)
    (case $kind
        (
            (NewTask (HostInput NewTask))
            ($_ (HostInput Held MissingCommitment))
        )
    )
)

;; Example: ambiguous input returns Held without replacing the open commitment.
(= (hostIngressDecision $kind)
    (case ($kind (commitmentSnapshot))
        (
            ((InvalidInput $_) (HostInput Held InvalidInput))
            ((RelationAnswer $_) (HostInput RelationAnswer))
            (($_ (CommitmentSnapshot $id $frame $revision Open $_))
                (hostIngressOpenDecision $kind $id $frame $revision))
            ($_ (hostIngressUnownedDecision $kind))
        )
    )
)

;; Example: replaying the same follow-up for the same owner appends no history.
(= (hostIngressFollowup $decision $message)
    (let $key (HostFollowup $decision $message)
        (if (== $key (get-state &last-host-followup))
            $decision
            (progn
                (hostIngressMutate FollowUp $message)
                (change-state! &last-host-followup $key)
                $decision
            )
        )
    )
)

;; Example: retain a Held diagnostic while keeping case branch outputs separate.
(= (hostIngressRetain $decision) $decision)

;; Example: remember the successor identity, never treat a stale predecessor as current.
(= (hostIngressReplaceOnce $decision $message)
    (let*
        (
            ($change (sread (py-call (host_ingress.replace_change $message))))
            ($result (hostIngressTransition $decision Replace $change))
        )
        (progn
            (change-state! &last-host-followup ())
            (case $result
                (
                    ((HostInput Replaced $_ $next $frame $revision)
                        (change-state! &last-host-replacement
                            (HostReplacement (HostInput Replace $next $frame $revision)
                                $message $result)))
                    ($_ False)
                )
            )
            $result
        )
    )
)

;; Example: redelivery against the successor returns the original replacement receipt.
(= (hostIngressReplacement $decision $message)
    (case (get-state &last-host-replacement)
        (
            ((HostReplacement $decision $message $receipt) $receipt)
            ($_ (hostIngressReplaceOnce $decision $message))
        )
    )
)

;; Example: Held has no frame effects; NewTask delegates to Core's admission.
(= (hostIngressApply $decision $message)
    (case $decision
        (
            ((HostInput FollowUp $_ $_ $_)
                (hostIngressFollowup $decision $message))
            ((HostInput Replace $_ $_ $_)
                (hostIngressReplacement $decision $message))
            ((HostInput Correction $_ $_ $_)
                (hostIngressCorrection $decision $message))
            ((HostInput RelationAnswer)
                (hostRecordRelationAnswer (sread (py-call (host_ingress.relation_answer $message)))))
            ((HostInput Cancel $_ $_ $_)
                (progn
                    (change-state! &last-host-followup ())
                    (hostIngressTransition $decision Cancel
                        (sread (py-call (host_ingress.cancel_change $message))))
                ))
            ((HostInput NewTask)
                (progn
                    (hostIngressMutate NewTask $message)
                    (change-state! &last-host-followup ())
                    (hostIngressRetain $decision)
                ))
            ($_
                (progn
                    (change-state! &last-host-followup ())
                    (hostIngressRetain $decision)
                ))
        )
    )
)

;; Example: the Core ingress callback retains its typed routing diagnostic.
(= (ingestHostMessage $message)
    (let $result (hostIngressParsed (sread (py-call (host_ingress.parse_transport $message (eval (commchannel))))))
        (progn
            (change-state! &last-host-input $result)
            $result
        )
    )
)

;; Example: (hostIngestText "follow-up: include examples") routes trusted host text
;; that did not arrive through a transport.
(= (hostIngestText $message)
    (hostIngressParsed (sread (py-call (host_ingress.parse_input $message))))
)

;; Example: held unrelated text is not fresh input to the current task's signals.
(= (hostInputIsFresh)
    (case (get-state &last-host-input)
        (
            ((HostInput Held $_) False)
            ((HostInput Cancelled $_ $_ $_) False)
            ((HostInput CorrectionRecorded $_) False)
            ((HostInput RelationAnswerRecorded $_ $_ $_ $_) False)
            ($_ (get-state &core-loop-new-message))
        )
    )
)
