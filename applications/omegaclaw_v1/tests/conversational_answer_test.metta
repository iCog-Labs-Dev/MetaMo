;; A prepared conversational answer must reach respond, even when the message
;; scores as an execution request ("can you write to file?").
!(import! &self fixtures/boundary_loop)

!(test (boundaryStart) 1)
!(test (boundaryCycle conversational-setup) 1)
!(test (!= (activeFrameBundle) ()) True)

;; Install the host's prepared answer for this cycle, owner and task.
;; Example: (installConversationalAnswer) -> a PreparedHostOperation with
;; (NoToolEvidenceReady Conversation $task) readiness
(= (installConversationalAnswer)
    (change-state! &prepared-host-operation
        (PreparedHostOperation (get-state &operation-context) (commitmentSnapshot)
            (send "No file tools are available here.")
            (AdmissionRequest propose-candidate current-frame respond)
            (PolicyOperation (candidate respond) (target (get-state &cfv2-current-frame-id))
                (skill "send") (permissions ("channels.send")) (egress ("local:stdout"))
                (costs ((ResourceCost "commands" "units" 1))))
            (NoToolEvidenceReady Conversation
                (let (CommitmentSnapshot $_ $_ $_ $_ $summary) (commitmentSnapshot) $summary)) "answer-key-1"
            (PreparedRouting local none))))

;; The live trace: execution-request 0.72 raises opportunity above the 0.50 intent
;; threshold, so a fresh request routes to execution or clarification.
!(collapse (let $old (match &appraisal-space (appraisal opportunity $v) (appraisal opportunity $v))
   (remove-atom &appraisal-space $old)))
!(add-atom &appraisal-space (appraisal opportunity 0.65))
!(installConversationalAnswer)
!(test (responseCandidateAvailable (activeFrameBundle) respond) True)
!(test (responseCandidateAvailable (activeFrameBundle) ask-clarification) False)
!(test (responseCandidateAvailable (activeFrameBundle) execute-skill) False)
!(test (preparedConversationalResponseReady (activeFrameBundle)) True)
!(test (preparedResponseKind (activeFrameBundle)) Conversation)

;; Once answered, the answer no longer decides selection.
!(change-state! &answered-operation-key "answer-key-1")
!(test (preparedConversationalResponseReady (activeFrameBundle)) False)
!(test (preparedResponseKind (activeFrameBundle)) NoPreparedResponse)
!(change-state! &answered-operation-key ())

;; Read-evidence answers keep the existing routing.
!(change-state! &prepared-host-operation ())
!(test (preparedResponseKind (activeFrameBundle)) NoPreparedResponse)
