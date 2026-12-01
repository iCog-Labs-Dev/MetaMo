;; Bounded NARS/PLN inference -> existing advisory proposal boundary.
;; Caller supplies Sentence facts from an admitted frame slice, with stable
;; evidence stamps. No raw history, frame mutation, or execution occurs here.
;; Optional extension: import composition.metta first for policy/scoring.
;; This extension owns proposal adapter and engine loading. Core composition
;; never imports either. Native PeTTa callers must load this extension once and
;; must not separately reload reasoner_proposals (which owns mutable audit state).
!(import! &self (library MetaMo applications/omegaclaw_v1/reasoners/reasoner_proposals))
;; Composition and proposal helpers already supply the contract prerequisites.
!(import! &self (library MetaMo applications/omegaclaw_v1/reasoners/host_reasoner_contract_data))
!(import! &self (library MetaMo applications/omegaclaw_v1/reasoners/reasoner_fact_translation))

!(import_prolog_functions_from_file
   (library MetaMo applications/omegaclaw_v1/reasoners/reasoner_engines.pl)
   (loadReasonerEngines reasonerEngineBudget))
!(loadReasonerEngines)

;; Explicit small MVP inference budget; callers can supply tighter limits.
(= (reasonerInferenceLimits) (InferenceLimits 8 10 40))
(= (reasonerQuery nars $facts $query (InferenceLimits $steps $tasks $beliefs))
   (progn (reasonerEngineBudget $steps $tasks $beliefs)
      (MetaMoNARS.NARS.Query $facts $query $steps $tasks $beliefs)))
(= (reasonerQuery pln $facts $query (InferenceLimits $steps $tasks $beliefs))
   (progn (reasonerEngineBudget $steps $tasks $beliefs)
      (MetaMoPLN.PLN.Query $facts $query $steps $tasks $beliefs)))

;; Query a registered candidate recommendation for this exact frame. Merely
;; asking the question does not supply the conclusion: inference must return
;; positive support. Preserve both truth components and the original stamps.
;; Example: an invalid ID or prediction returns () before querying an engine.
(= (reasonerInferProposal $engine $id $frame $facts $candidate $prediction $limits)
   (if (tpAllTrue ((or (== $engine nars) (== $engine pln))
          (reasonerProposalIdValid $id)
          (reasonerProposalCandidateValid $candidate)
          (reasonerProposalTargetValid propose-candidate (FrameTarget $frame))
          (reasonerProposalPayloadValid $prediction)))
       (let* (
          ($query (Recommend $frame $candidate))
          ($result (reasonerQuery $engine $facts $query $limits)))
          (reasonerInferenceResultToProposal
             $engine $id $frame $facts $query $candidate $prediction $result))
       ()))

;; No inferred result produces no proposal.
;; Example: (reasonerInferenceResultToProposal nars p f () q respond prediction ()) -> ().
(= (reasonerInferenceResultToProposal
      $engine $id $frame $facts $query $candidate $prediction ()) ())

;; Validate numerical representation before testing positive recommendation strength.
;; Example: (reasonerPositiveInference "1.0" 0.9) -> False.
(= (reasonerPositiveInference $value $confidence)
    (if (and (fsNumberIn $value 0 1) (reasonerProposalConfidenceValid $confidence))
        (and (> $value 0.5) (> $confidence 0.0))
        False
    )
)

;; Preserve inference support only when the final targeted proposal is valid.
;; Example: a positive result with empty evidence returns ().
(= (reasonerInferenceResultToProposal
      $engine $id $frame $facts $query $candidate $prediction
      ((stv $value $confidence) $evidence))
    (if (reasonerPositiveInference $value $confidence)
        (let*
            (
                ($proposal
                    (case $engine
                        (
                            (nars (narsFactsToProposal $id $facts $query
                                (InferenceTruth nars (stv $value $confidence))
                                $confidence $evidence $candidate $prediction))
                            (pln (plnFactsToProposal $id $facts $query
                                (InferenceTruth pln (stv $value $confidence))
                                $confidence $evidence $candidate $prediction))
                        )
                    )
                )
                ($targeted (reasonerProposalForFrame $frame $proposal))
            )
            (if (reasonerProposalValid $targeted) $targeted ())
        )
        ()
    )
)

;; Retain the exact native frame ID while replacing the adapter's local marker.
;; Example: a valid inference for Frame-A retains (FrameTarget Frame-A).
(= (reasonerProposalForFrame $frame
      (ReasonerMotivationalProposal $id $source $kind $_target $candidate
         $claim $support $confidence $evidence $prediction))
   (ReasonerMotivationalProposal $id $source $kind (FrameTarget $frame)
      $candidate $claim $support $confidence $evidence $prediction))

;; Host can submit the returned proposal to reasonerProposalDecision or
;; reasonerProposalToSchedulerDirective. () means no supported proposal.

;; Convenience boundary for the host: infer, then use the existing auditable
;; scheduler-directive conversion. No conclusion produces no directive.
(= (reasonerInferDirective $engine $id $bundle $state $facts $candidate $prediction $limits)
   (let $proposal (reasonerInferProposal $engine $id
         (frameBundleCurrentId $bundle) $facts $candidate $prediction $limits)
      (if (== $proposal ()) ()
          (reasonerProposalToSchedulerDirective $bundle $state $proposal))))

(: ExpectedCandidateOutcomeType Type)
(: ExpectedCandidateOutcome (-> Expression Number ExpectedCandidateOutcomeType))
(: CandidateSucceedsType Type)
(: CandidateSucceeds (-> Expression Symbol CandidateSucceedsType))

;; Recommendation truth is not a probability of success; query that claim separately.
;; Example: absent CandidateSucceeds knowledge keeps a legacy prediction ungraded.
(= (reasonerCandidateForecast $engine $frame $facts $candidate $limits)
    (case (once (reasonerQuery $engine $facts (CandidateSucceeds $frame $candidate) $limits)) (
        (((stv $probability $confidence) $_evidence)
            (if (and (fsNumberIn $probability 0 1) (fsNumberIn $confidence 0.000000000001 1))
                (ExpectedCandidateOutcome $candidate $probability)
                (ExpectedCandidateOutcome $candidate)))
        ($_ (ExpectedCandidateOutcome $candidate)))))

;; Attach only a separately derived forecast; preserve recommendation support and confidence.
;; Example: a low success probability remains negative evidence rather than being discarded.
(= (reasonerCandidateProposal $engine $id $frame $facts $candidate $limits)
    (let $prediction (once (reasonerCandidateForecast $engine $frame $facts $candidate $limits))
        (once (reasonerInferProposal $engine $id $frame $facts $candidate $prediction $limits))))


;; Local adapter collection preserves translated Sentence truth and evidence unchanged.
;; Native rules must be explicitly configured; absence of rules invents no recommendation.
;; Example: an enabled adapter with no supported conclusion returns NoConclusion.
(= (collectBuiltinHostReasoner $invocation $view $actions)
    (let* (
        ($runtime (eval (hostReasonerRuntimeBinding (mrcValue $invocation 2))))
        ((HostReasonerRuntime $_ $_ $_ $_ $confidence) $runtime)
        ($engine (eval (mrcValue (hostReasonerRegistration) 4)))
        ($limits (mrcValue $invocation 12))
        ($translated (translateReasonerAdmittedView $engine $view $confidence))
    )
        (case $translated (
            ((ReasonerTranslatedFacts $_ $_ (facts $facts))
                (let* (
                    ($count (min (mrcValue $limits 3) (mrcValue $limits 5)))
                    ($candidates (frameStateTake $count (map-atom $actions $action (actionId $action))))
                    ($steps (if (== $candidates ()) 0 (floor-math (/ (mrcValue $limits 5) (* 2 (size-atom $candidates))))))
                    ($queue (mrcValue $limits 6))
                    ($proposals (if (or (== $steps 0) (== $queue 0)) ()
                        (filter-atom (map-atom $candidates $candidate
                            (eval (reasonerCandidateProposal $engine (repr ($candidate (mrcValue $invocation 1)))
                                (mrcValue $invocation 7) $facts $candidate
                                (InferenceLimits $steps $queue $queue)))) $proposal (!= $proposal ()))))
                    ($id (mrcValue $invocation 1))
                    ($adapter (mrcValue $invocation 2))
                    ($status (if (== $proposals ()) NoConclusion Proposals))
                )
                    (quote (ReasonerIntakeResult (invocation-id $id) (adapter $adapter)
                        (status $status) (proposals $proposals) (diagnostics ())))))
            ($_ (eval (hostReasonerEmptyIntake $invocation InvalidOutput)))
        ))
    )
)
