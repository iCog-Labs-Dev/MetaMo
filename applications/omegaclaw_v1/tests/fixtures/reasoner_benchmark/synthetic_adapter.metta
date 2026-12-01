;; Native NARS/PLN inference with a shared, explicitly external conditional-count learner.
!(import! &self (library MetaMo applications/omegaclaw_v1/reasoners/reasoner_integration))
(: WorldCaseType Type)
(: WorldCase (-> Expression Symbol Expression WorldCaseType))
(: WorldDistractorType Type)
(: WorldDistractor (-> Number Number WorldDistractorType))

;; Example: the runtime receives only current public features and previously observed local evidence.
(= (benchmarkSyntheticFacts)
    (sread (py-call (benchmark_world.synthetic_facts
        (repr (mrcValue (hostReasonerRegistration) 4)) (get-state &cfv2-current-frame-id)))))

;; Example: source-specific inference remains native; no probability is read from the oracle.
(= (benchmarkSyntheticLoad)
    (configureHostReasonerRuntime (repr (argk "reasoner"))
        (HostReasonerRuntime "local-libraries" benchmarkSyntheticCollect benchmarkSyntheticNotify
            (HostReasonerFactProvider benchmarkSyntheticFacts) 0.9)))

;; Application advisory strength is probability times evidence confidence; native truth stays in support.
;; Example: include negative probabilities rather than discarding forecasts below one half.
(= (benchmarkSyntheticProposal $engine $invocation $facts $candidate $steps)
    (let* (
        ($frame (mrcValue $invocation 7))
        ($query (CandidateSucceeds $frame $candidate))
        ($limits (mrcValue $invocation 12))
        ($queue (mrcValue $limits 6))
        ($result (once (reasonerQuery $engine $facts $query
            (InferenceLimits $steps $queue $queue)))))
        (case $result (
            (((stv $probability $confidence) $evidence)
                (ReasonerMotivationalProposal (repr ($candidate (mrcValue $invocation 1))) $engine propose-candidate
                    (FrameTarget $frame) $candidate (InferredConclusion $engine $query)
                    (InferenceSupport $engine $facts (InferenceTruth $engine (stv $probability $confidence)))
                    (* $probability $confidence) (EvidenceReferences $evidence) (ExpectedCandidateOutcome $candidate $probability)))
            ($_ ())))))

;; Example: candidates come from the automatically admitted native pool, within invocation ceilings.
(= (benchmarkSyntheticCollect $invocation $view $actions)
    (let* (
        ($engine (mrcValue (hostReasonerRegistration) 4))
        ($translated (translateReasonerAdmittedView $engine $view 0.9))
        ((ReasonerTranslatedFacts $_ $_ (facts $facts)) $translated)
        ($steps (floor-math (/ (mrcValue (mrcValue $invocation 12) 5) (max 1 (size-atom $actions)))))
        ($_ (py-call (benchmark_world.synthetic_prepare (mrcValue $invocation 1))))
        ($proposals (filter-atom (map-atom $actions $action
            (benchmarkSyntheticProposal $engine $invocation $facts (actionId $action) $steps)) $p (!= $p ())))
        ($status (if (== $proposals ()) NoConclusion Proposals))
        ($id (mrcValue $invocation 1)) ($adapter (mrcValue $invocation 2)))
        (quote (ReasonerIntakeResult (invocation-id $id) (adapter $adapter)
            (status $status) (proposals $proposals) (diagnostics ())))))

;; Example: supported automatic feedback updates only the actually observed candidate's feature bucket.
(= (benchmarkSyntheticNotify $stage $invocation $payload)
    (case ($stage $payload) (
        ((Observation (OperationOutcome $decision $_ $status $_))
            (py-call (benchmark_world.synthetic_observe (mrcValue $invocation 1) (index-atom $decision 2) $status)))
        ($_ True))))

;; Example: positive influence uses distinct retained calibration grades from this configuration only.
(= (benchmarkSyntheticActivate $id $cycle)
    (let $cap (py-call (benchmark_world.synthetic_influence $cycle))
        (if (<= $cap 0) True
            (let* (
                ($ids (map-atom (hostReasonerAssessments) $row (index-atom $row 1)))
                ($result (configureHostReasonerInfluence $id $cap $ids)))
                (progn
                    (py-call (benchmark_world.synthetic_activation $cycle $cap (repr $result)))
                    (if (== $result True)
                        (let (HostReasonerControls $collection $_ $assessment $learning) (hostReasonerControlsFor $id)
                            (progn (configureHostReasonerControls $id
                                (HostReasonerControls $collection (influence True) $assessment $learning))
                                (benchmarkReport $id))) True))))))

;; Example: calibration starts with zero influence even when evaluation requests a positive cap.
(= (benchmarkSyntheticControls $id $controls $cap)
    (if (== $id "disabled") 1
        (let (HostReasonerControls (collection $collect) $_ (assessment $assess) (learning $learn)) $controls
            (progn
                (benchmarkRequire (configureHostReasonerInfluence $id 0 ()))
                (benchmarkRequire (configureHostReasonerControls $id
                    (HostReasonerControls (collection $collect) (influence False) (assessment $assess) (learning $learn))))))))

;; Example: assessment is explicit and outside dispatch; raw receipts remain immutable and ungraded.
(= (benchmarkSyntheticAssess $id)
    (if (or (== $id "disabled") (== (hostReasonerReceipts) ())) True
        (let* (
            ($receipt (car-atom (hostReasonerReceipts)))
            ($selection (index-atom $receipt 2))
            ($batches (filter-atom (hostReasonerAdmissions) $batch
                (== (index-atom $batch 2) (index-atom $selection 2))))
            ($rows (if (== $batches ()) () (index-atom (car-atom $batches) 3)))
            ($observed (filter-atom $rows $row
                (hostReasonerCandidateObserved (index-atom $row 1) $selection))))
            (progn
                (if (== $observed ()) True
                    (assessHostReasonerProposalOutcome (index-atom (car-atom $observed) 1) (index-atom $receipt 1)))
                True))))

;; Example: registration declares actual observed-outcome learning support for this fixture adapter.
!(let* (
    ($id (repr (argk "reasoner")))
    ($source (if (== $id "synthetic-nars") nars pln))
    ($limits (benchmarkIntakeLimits)))
    (registerHostReasoner
        (ReasonerAdapterRegistration (adapter $id) (contract-version 1) (configuration-version "synthetic-1")
            (source $source) (capabilities (ReasonerCapabilities (proposal-kinds (propose-candidate))
                (candidates (retrieve-memory search-knowledge learn background-work))
                (prediction-schemas ("ExpectedCandidateOutcome")) (feedback (Observation)))) (limits $limits))
        (quote benchmarkSyntheticLoad)))
