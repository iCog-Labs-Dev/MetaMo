# How one interaction crosses the host code

This map follows one user message from the transport to task completion. For
each phase it names the entry point, the owning file, the languages crossed and
the state written. It also lists every Python/Prolog crossing in the host code
and the mutable state each phase owns. Use it to plan host refactoring; it
describes the code as of 13 December 2026.

Paths are relative to `MetaMo/applications/omegaclaw_v1/`. "Core" means
`repos/OmegaClaw-Core/`.

## Phases

| # | Phase | Entry point | Owner | Crossings | State written |
| --- | --- | --- | --- | --- | --- |
| 0 | Startup | `run.metta` → `initMetaMoDispatch`, `initializeHostStartup` | `host/host_startup.metta`, `host/dispatch.metta`, `host/host_provisioning.py` | MeTTa → Python (`configure_startup`) → Prolog (`mm_dispatch_register`, `mm_dispatch_set_policies`, `mm_completion_install`) and back into MeTTa (`tpScopeValid`, `tpOperationValid`) | Prolog `mm_dispatch_*`, `mm_completion_policy`; Core loop hooks |
| 1 | Ingress | Core loop → `coreLoopIngestReceived` → `ingestHostMessage` | `host/host_ingress.metta`, `host/host_ingress.py`, `host/host_ingress.pl` | MeTTa → Python (`parse_transport`, text parsing only); MeTTa → Prolog (`hostIngressRoute`, dispatch mutex) → MeTTa (`hostIngressDecision`, `hostIngressApply`) | `&last-host-input`, `&host-response-input`, `&host-transport-input`, frame state via Core |
| 2 | Prepare | Core loop → `prepareHostStartup` | `host/host_startup.metta`, `host/host_provisioning.py`, `host/commitments.pl` | MeTTa → Prolog (`completeHostFrame`, `admitHostCommitment`); MeTTa → Python (`provision_admitted_task`) → Prolog (`mm_dispatch_task_owner`) | `&new-msg-flag`, `&last-host-*`, commitment ledger, task policies |
| 3 | Context and selection | Core loop → `metaMoContext` → `captureCandidateOperations` → `captureHostOperations` | `bridge.metta`, `host/operation_selection.metta`, `host/host_operations.py`, `host/host_requirements.py` | MeTTa → Python (`capture`) → provider calls (requirements, reply preparation) and Prolog (`mm_dispatch_resolve`, `coreDispatchCapture`) → MeTTa (`frameStateForMetaMo`) | `&operation-context`, `&prepared-host-operation`, `&host-task-requirements`, `&selected-host-operation`, `&selected-operation-decision` |
| 3a | Read plans | `prepareAutomaticReadPlan`, `hostAdmitContinuation` | `host/dispatch.metta`, `host/host_continuation.metta`, `host/host_operations.py` | MeTTa → Python (`prepare_automatic_read_plan`, `admit_read_plan`) → provider → Prolog mutex → MeTTa (`continuationAdmitReads`) | `&host-continuation`, continuation views |
| 4 | Command source | Core loop → `selectedHostCommandPlan` | `host/operation_selection.metta` | none | none |
| 5 | Dispatch | Core loop → `selectedHostTicket`, `dispatchSelectedHostCommand` → `coreDispatchCommand` | `host/operation_selection.metta`, `host/dispatch.pl`, `host/ticket_dispatch.pl` | MeTTa → Prolog (dispatch mutex, gates) → Python (`irc_route_snapshot`, `acquire_irc_route`, `release_irc_route`) → Core handler | MetaMo ticket ledger, budget reservations |
| 6 | Outcome | dispatch callback → `ingestOperationOutcome`; `observeHostUncertainty` | `host/operation_selection.metta`, `host/host_continuation.pl` | MeTTa → Prolog (`oc_dispatch_result`) → MeTTa | `&last-operation-outcome`, `&operation-feedback`, `&recovery-view` |
| 7 | Feedback and completion | `applyOperationOutcome`, `completeHostConversation` | `host/operation_selection.metta`, `host/host_completion.metta`, `host/dispatch.pl`, `host/commitments.pl` | MeTTa ↔ Prolog | commitment ledger, `&task-execution-observed` |
| 8 | Continuation and correction | `prepareAutomaticContinuationResume`, `hostResumeContinuation`, `hostInstallAdmittedContinuation` | `host/dispatch.metta`, `host/host_continuation.metta`, `host/host_operations.py` | MeTTa → Prolog (`host/host_continuation.pl`, dispatch mutex) → MeTTa | `&host-continuation`, `&continuation-*` |

Phases 1–7 run once per Core loop iteration; phase 0 runs once per process.

## Python/Prolog crossings

Baseline: 35 `janus.query_once` calls carrying about 275 lines of embedded
Prolog, and 3 `py_call`s from `host/dispatch.pl`. Current state: 22 Janus
calls, each naming one predicate in a `host/*.pl` file, and no embedded Prolog
in Python. The tables keep the baseline classification and record what changed.
Classification:

- **Keep**: the crossing needs Python (provider, socket, JSON, storage).
- **Prolog**: move the embedded query into a named predicate in a `.pl` file.
- **MeTTa**: the Python function only validates input and forwards; call the
  Prolog/MeTTa path directly from MeTTa.
- **Provider**: lock → release → provider call → relock and recheck; becomes one
  Prolog predicate with a single `py_call` to the provider.

### `host/host_operations.py`

| Function | Janus calls | What it does | Class |
| --- | --- | --- | --- |
| `capture` | 1 | Resolves bindings and captures tickets under the dispatch mutex | Done: `hostCaptureOperations` in `host/host_preparation.pl`, called from MeTTa |
| `admit_read_plan` | 1 | Checks a read plan against the live catalog | Done: `host/host_continuation.pl` |
| `admit_correction` | 1 | Re-admits a recorded correction | Done: `host/host_continuation.pl` |
| `resume_continuation` | 1 | Resumes an admitted correction | Done: `host/host_continuation.pl` |
| `begin_continuation` | 1 | Starts a continuation in the session | Done: `host/host_continuation.pl` |
| `install_admitted_continuation` | 1 | Installs an admitted plan for its context | Done: `host/host_continuation.pl` |
| `observe_pending_invocation` | 1 | Ingests Core's retained uncertain result | Done: `host/host_continuation.pl` |
| `_retain_read_requirement` | 1 | Records `Files` in the requirements state | Done: `hostRetainReadRequirement` |
| `_publish_requirements` | 1 | Publishes a classification after a provider call | Provider (publication is now `hostPublishRequirements`) |
| `queue_response_preparation` | 3 | Queues a reply request with its owner | Done: `hostRequirementsView` and existing named predicates; Python keeps argument validation |
| `_read_plan_context`, `prepare_automatic_read_plan` | 2 | Extracts a read plan with a provider and installs it | Provider (view is now `hostReadPlanView`) |
| `_queue_continuation_response`, `_queue_automatic_response` | 2 | Queues reply preparation | Provider (view is now `hostAutomaticResponseView`) |
| `_prepare_requirement_clarification` | 3 | Prepares a clarification question | Provider |
| `_prepare_pending_response` | 2 | Prepares a reply and publishes it | Provider |

### `host/host_dispatch_config.py` (provisioning now in `host/host_provisioning.py`)

| Function | Janus calls | What it does | Class |
| --- | --- | --- | --- |
| `provision_startup`, `provision`, `provision_idle`, `clear_task_policy` | 7 | Installs parsed configuration into the Prolog catalog | Done: `host/host_provisioning.pl`; Python keeps JSON parsing |
| `complete_host_frame` | 1 | Completes the frame of a finished commitment | Done: `completeHostFrame` in `host/dispatch.pl` |
| `admit_startup_commitment` | 1 | Opens a commitment for an admitted frame | Done: `admitHostCommitment` in `host/dispatch.pl` |
| `provision_admitted_task` | 1 | Installs task policies for the open commitment | Done: `hostTaskOwnerState`; stays in Python because it drives the Python-held configuration |

### `host/host_ingress.py`

| Function | Janus calls | What it does | Class |
| --- | --- | --- | --- |
| `ingest` | 1 | Applies the ingress decision for normalized input | Done: `hostIngressRoute` in `host/host_ingress.pl`; Python keeps `parse_transport`/`parse_input` |
| `correct` | 1 | Correlates a correction with the current frame | Done: `hostIngressCorrect`; Python keeps `correction_request` |
| `apply_transition` | 1 | Applies a commitment transition | Done: `hostApplyTransition` |
| `mutate` | 1 | Runs a handler under the dispatch mutex | Done: `hostIngressMutate` |

### `host/dispatch.pl`

| Call | What it does | Class |
| --- | --- | --- |
| `py_call(host_routes:irc_route_snapshot())` | Reads the live IRC route | Keep (socket state lives in Core `channels/irc.py`) |
| `py_call(host_routes:acquire_irc_route())` | Holds the route during a send | Keep |
| `py_call(host_routes:release_irc_route())` | Releases the route | Keep |

The three route calls go through `host/host_routes.py`, which reads Core's
`irc` module; that keeps socket access in Python and out of `host_operations`.

## Remaining crossings and why

`tests/host_boundary_test.py` fails if a `host/*.py` file contains Prolog source
or a Janus call that is not one predicate applied to variables, and prints the
current counts.

| Caller | Predicates | Why the crossing stays |
| --- | --- | --- |
| `host_operations.py` requirements and read-plan paths | `hostRequirementsView`, `hostReadPlanView`, `hostRetainReadRequirement`, `hostPublishRequirements`, `mm_install_read_plan` | A provider call (requirements classification, read-plan extraction) runs between a locked view and a locked publication |
| `host_operations.py` reply preparation | `hostAutomaticResponseView`, `mm_continuation_response_input`, `mm_response_plan_contract`, `mm_response_conversation_source`, `mm_response_clarification_source`, `mm_response_capture`, `mm_response_publish` | Same: the reply provider runs outside the lock; publication rechecks owner, snapshot and epoch |
| `host_provisioning.py` | `hostInstallConfig`, `hostStartupFrame`, `hostInstallStartupConfig`, `hostTaskOwnerState`, `hostClearTaskPolicy`, `hostIdleOwner`, `hostInstallIdle`, `hostRevokeIdleMaintenance` | The JSON configuration is parsed (`host_dispatch_config.py`) and held (`host_provisioning.py`) in Python; installation is a locked Prolog transaction |
| `host/dispatch.pl` route guard | `py_call` to `host_routes` (3) | IRC socket state lives in Core's Python `channels/irc.py` |

## Mutable state

### Reset at session start (`initOperationSession`)

`&operation-context`, `&selected-host-operation`, `&selected-operation-decision`,
`&selected-operation-commitment`, `&selected-signal-owner`,
`&last-operation-outcome`, `&prepared-host-operation`, `&host-response-input`,
`&host-transport-input`, `&host-task-requirements`,
`&host-clarification-question`, `&selected-answer-key`,
`&answered-operation-key`, `&applied-operation-decision`,
`&operation-failure-streak`, `&host-recovery`, `&recovery-view`,
`&operation-feedback`, `&task-execution-observed`, `&host-continuation` and the
`&continuation-*` states.

### Reset every cycle (`beginOperationCycleForFrame`)

`&selected-host-operation`, `&selected-operation-decision`,
`&selected-clarification-recovery`; `&operation-context` advances its cycle.

### Written by more than one language

| State | Writers | Note |
| --- | --- | --- |
| `&prepared-host-operation` | `host/operation_selection.metta`, `host/host_continuation.metta`, `host/dispatch.pl`, `host/host_ingress.pl` | Four writers in two languages; give it one owner |
| `&host-task-requirements` | `host/operation_selection.metta`, `host/host_operations.py` | Python writes through Janus |
| `&host-response-input`, `&host-transport-input` | `host/operation_selection.metta`, `host/host_ingress.pl` | Prolog writes under the dispatch mutex |
| `&selected-host-operation` | `host/operation_selection.metta`, `bridge.metta` | Both MeTTa |

### Prolog-owned state

| Facts | Owner | Reset |
| --- | --- | --- |
| `mm_dispatch_binding/3`, `mm_dispatch_policies/2`, `mm_dispatch_owner/1` | `host/dispatch.pl` | Replaced on provisioning; cleared by `clear_task_policy` |
| `mm_completion_policy/2` | `host/dispatch.pl` | Replaced on provisioning |
| `mm_commitment/5`, `mm_commitment_current/1` | `host/commitments.pl` | Explicit commitment events only |
| `mm_maintenance_*` | `host/host_maintenance.pl` | Per maintenance job and session |
