;; Trusted comparator routes use retained adapter/configuration/schema identities.
(: HostReasonerComparatorType Type)
(: HostReasonerComparator
    (-> Expression Expression Expression Expression Expression HostReasonerComparatorType))
!(bind! &host-reasoner-comparators (new-state ()))

(: CandidateOutcomeObservationType Type)
(: CandidateOutcomeObservation (-> Expression Expression Symbol CandidateOutcomeObservationType))
(: CandidateOutcomeScoresType Type)
(: CandidateOutcomeScores (-> Number Number Number CandidateOutcomeScoresType))

;; Probability is explicit; inference confidence is not a substitute for it.
;; Example: (ExpectedCandidateOutcome respond 0.8) predicts dispatch success.
(= (candidateOutcomePredictionValid $prediction)
    (case $prediction (
        ((ExpectedCandidateOutcome $operation $probability)
            (and (is-ground $operation) (fsNumberIn $probability 0 1)))
        ($_ False))))

;; A definite denial is zero dispatch success; missing/uncertain evidence stays unknown.
;; Example: (candidateOutcomeBinary Denied) -> 0.
(= (candidateOutcomeBinary $status)
    (case $status ((Success 1) (Failure 0) (Denied 0) ($_ Unknown))))

;; Clip only the logarithm at 1e-12 so certain mistakes remain finite in JSON.
;; Example: (candidateOutcomeScores 0.8 1) -> Brier 0.04, log loss about 0.223, hit 1.
(= (candidateOutcomeScores $probability $outcome)
    (let* (
        ($error (- $probability $outcome))
        ($likelihood (if (== $outcome 1) $probability (- 1 $probability)))
        ($loss (- 0 (log-math 2.718281828459045 (max 0.000000000001 $likelihood)))))
        (CandidateOutcomeScores (* $error $error) $loss $outcome)))

;; Compare only the predicted candidate or exact operation in the correlated observation.
;; Example: a prediction for search cannot be graded using a read result.
(= (compareReasonerCandidateOutcome $prediction $observation)
    (if (candidateOutcomePredictionValid $prediction)
        (case ($prediction $observation) (
            (((ExpectedCandidateOutcome $operation $probability)
              (CandidateOutcomeObservation $candidate $command $status))
                (let $outcome (candidateOutcomeBinary $status)
                    (if (and (or (== $operation $candidate) (== $operation $command))
                             (!= $outcome Unknown))
                        (let (CandidateOutcomeScores $brier $_ $_)
                            (candidateOutcomeScores $probability $outcome)
                            (ReasonerPredictionComparison
                                (if (== $outcome 1) Confirmed Refuted) (- 1 $brier)))
                        (ReasonerPredictionComparison Unresolved Ungraded))))
            ($_ (ReasonerPredictionComparison Unresolved Ungraded))))
        (ReasonerPredictionComparison Unresolved Ungraded)))

;; Lookup never consults a process-wide active comparator or prediction-supplied function.
;; Example: routes for two configuration versions cannot adopt each other's evaluator.
(= (hostReasonerComparatorFor $adapter $configuration $schema)
    (let $rows (filter-atom (get-state &host-reasoner-comparators) $row
        (and (== (mrcValue $row 1) $adapter)
            (and (== (mrcValue $row 2) $configuration) (== (mrcValue $row 3) $schema))))
        (if (== (size-atom $rows) 1) (car-atom $rows) ()))
)

;; Register only trusted symbols for a schema declared by the registered adapter.
;; Example: (configureHostReasonerComparator "adapter" "ExpectedResult" "v1" compareResult).
(= (configureHostReasonerComparator $adapter $schema $version $function)
    (case (registeredHostReasoner $adapter) (
        ((HostReasonerAdapter $registration $_)
            (if (tpAllTrue ((mrcText $schema) (mrcText $version)
                    (!= (collapse (translatePredicate (atom $function))) ())
                    (tpContains (mrcValue (mrcValue $registration 5) 3) $schema)))
                (let* (
                    ($configuration (mrcValue $registration 3))
                    ($route (quote (HostReasonerComparator (adapter $adapter)
                        (configuration-version $configuration) (schema $schema)
                        (version $version) (function $function))))
                ) (retainHostReasonerComparator $route))
                (ReasonerAssessmentRejected InvalidComparator)))
        ($_ (ReasonerAssessmentRejected InvalidComparator))))
)

;; Retained intake freezes routing, including an implicit built-in or unsupported route.
;; Example: late registration cannot retroactively choose a more favorable evaluator.
(= (retainHostReasonerComparator $route)
    (let* (
        ($adapter (mrcValue $route 1))
        ($configuration (mrcValue $route 2))
        ($prior (hostReasonerComparatorFor $adapter $configuration (mrcValue $route 3)))
        ($invoked (filter-atom (hostReasonerCycles) $row
            (and (== (mrcValue (index-atom $row 2) 2) $adapter)
                (== (mrcValue (index-atom $row 2) 4) $configuration))))
    )
        (case (== $prior $route) (
            (True True)
            (False (if (!= $invoked ()) (ReasonerAssessmentRejected ComparatorAlreadyInvoked)
                (progn (change-state! &host-reasoner-comparators
                    (cons-atom $route (filter-atom (get-state &host-reasoner-comparators) $old
                        (!= $old $prior)))) True))))))
)

;; Trusted built-ins are fixed by schema; prediction data cannot choose an evaluator.
;; Example: candidate-outcome probability has its own versioned comparison route.
(= (defaultHostReasonerComparator $adapter $configuration $schema)
    (case $schema (
        ("ExpectedOperationResult"
            (HostReasonerComparator (adapter $adapter) (configuration-version $configuration)
                (schema $schema) (version "exact-operation-result-1") (function compareReasonerOperationResult)))
        ("ExpectedCandidateOutcome"
            (HostReasonerComparator (adapter $adapter) (configuration-version $configuration)
                (schema $schema) (version "candidate-outcome-1") (function compareReasonerCandidateOutcome)))
        ($_ ()))))

;; Resolve from the original invocation, with versioned trusted built-in routes.
;; Example: an undeclared prediction constructor remains unsupported even if a route exists.
(= (hostReasonerPredictionComparator $envelope)
    (let* (
        ($invocation (mrcValue $envelope 2))
        ($prediction (getProposalPrediction (mrcValue $envelope 4)))
        ($adapter (mrcValue $invocation 2))
        ($configuration (mrcValue $invocation 4))
        ($schema (if (and (== (get-metatype $prediction) Expression) (!= $prediction ()))
            (repr (car-atom $prediction)) ""))
        ($declared (tpContains (mrcValue (mrcValue $invocation 11) 3) $schema))
    )
        (if $declared
            (case (hostReasonerComparatorFor $adapter $configuration $schema) (
                (() (defaultHostReasonerComparator $adapter $configuration $schema))
                ($route $route))) ()))
)
