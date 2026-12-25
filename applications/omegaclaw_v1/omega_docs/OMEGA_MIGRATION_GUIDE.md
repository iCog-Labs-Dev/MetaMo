# Migrating the MetaMo integration to Omega

Prepared: 25 November 2026. Revised: 16 December 2026.

Move the working motivation and optional reasoner integration onto Omega's current
host architecture. Keep Omega responsible for frames, concrete operations and
execution. Preserve the existing motivational and reasoner behavior through
small, tested changes rather than replacing Omega with the older host.

This is an implementation guide, not a claim that migration has been performed.
The target files were inspected, but Omega was not installed or executed for this
document. Compatibility remains subject to the checks below.

## 1. Reference revisions and scope

| Component | Reference |
| --- | --- |
| Source MetaMo checkout | `2365ef9527396a25a363986056702dfec4cc0fa0` |
| Target repository | <https://github.com/iCog-Labs-Dev/Omega> |
| Inspected target commit | `ca386c071f09e0aee60ad67d1782493ad820a26b` (Omega `main` on 16 December 2026) |
| Source application | `MetaMo/applications/omegaclaw_v1/`; host integration under `host/` |
| Source host | Workspace `repos/OmegaClaw-Core/` with the overlay commits in `DEPENDENCIES.md` |
| Runtime | PeTTa, SWI-Prolog and Python/Janus; record exact local revisions and versions before starting |

Pin the target commit for the first migration. If a different Omega revision is
chosen, repeat the compatibility audit in section 2 before implementing against
it. Preserve the actual source host files and hashes: a repository name or
upstream revision does not identify local changes in the copied Core directory.

Initial scope is behavior parity with the source revision above:

- motivation, exact operation dispatch and observed feedback;
- task ingress, commitments, clarification, continuation plans and completion;
- sandboxed file reads and writes under a host-configured root;
- relation verification as a host command with stored evidence;
- optional reasoners and traces;
- Sleep maintenance (memory rent, recharge accounting, episode replay) and
  Rumination evidence restructuring.

Integer persistence migration, memory compression and re-encoding (declared
`DeferredOutOfScope`), and new benchmark environments are separate work.

### Known source limitations carried into the baseline

Record these as expected baseline behavior, not target regressions, until they
are fixed in the source:

- A task the host cannot complete (unsupported operation, rejected plan, failed
  step, unresolved clarification) leaves its commitment Open. Later unmarked
  input is held as `ExplicitFollowupRequired` without a reply until the user
  sends `cancel:`, `replace:` or `follow-up:`.
- Read and write plans complete only on a locally accepted answer, so on a
  transport channel such as IRC their commitment also stays Open.
- A write plan targets each path once, and writes do not create parent folders.

## 2. What Omega provides at the pinned revision

### Frames moved into a plugin

The target retains the familiar `Frame` fields, `RootFrame`, Fast/Slow modes and
many `cfv2-*` functions. This supports reuse of the bounded projection contract;
it does not establish full behavioral compatibility.

| Existing integration dependency | Target location or behavior | Migration consequence |
| --- | --- | --- |
| Core `src/context.metta` | `plugins/context/contextframe.metta`, imported into `&plugin-context` | Access frames through the plugin. Do not load a second copy of frame state. |
| Context initialization mixed with host startup | `plugins/context/context.metta`, `loadOmegaPlugin` | Initialize the integration after the plugin has enabled frames. |
| Frame helpers in Core `helper.py` | Plugin `frame_helpers.py` | Separate frame calls from remaining host helpers; verify Python module identity. |
| Core relation backend | Plugin `frame_relation.py` | Point relation verification at the target backend; audit relation semantics first. |
| Frame tools | Plugin `contextframeskill.metta` | Reuse tool registration rather than importing the old skill catalog. |
| Context handling inside the loop | `src/context_provider.metta` | Map integration phases onto the provider events below. |
| Old LLM helper/provider imports | `src/providers.metta`, `src/providers.py`, provider plugins | Adapt provider calls at the host boundary; keep structured results and resource accounting. |
| Old direct channel imports | Channel plugins in `config/plugins.yaml` | Keep target channel ownership; adapt observed send results without starting duplicate connections. |
| Old dispatch bridge and loop hooks | `src/loop_hooks.metta` on the local `feat/metamo-hooks` branch | MetaMo imports `(library MetaMoHost loop_hooks)`, which resolves to Core's `src/dispatch.metta` or Omega's `src/loop_hooks.metta`. The ticket ledger ships with MetaMo (`host/ticket_dispatch.pl`). |
| Core file skills behind the host gate | Omega `src/skills.metta` `read-file`, `write-file`, `write-file-b64`, `append-file`, limited by `get-io-policy` | See "File skills" below. |

The context plugin is disabled by default. Standalone startup enables it with
`contextFrame=enabled`, `OMEGA_contextFrame=enabled` or `contextFrame: enabled`
in `config/config.yaml`; the launcher uses `--context-frame enabled`. The plugin
must also stay listed in `config/plugins.yaml`. When enabled, a missing frame
dependency stops startup. An enabled MetaMo integration should likewise refuse
to start without frames, while plain Omega keeps working when it is disabled.

Keep the target's related-frame prompt composition and frame-history pruning.
Audit the bounded facts supplied to MetaMo separately from the larger prompt
projection; do not expose raw history because the provider can render it.

### The loop and its context events

`src/loop.metta` runs one iteration per wakeup:

1. It receives a message and calls `(context-event (Input msg isNew))` on every
   iteration. The return value becomes the user-role message text; it cannot
   stop the model request or supply a command.
2. It builds the system prompt with `getContext`, which calls
   `(context-event Prompt)`. This happens on every iteration, including idle
   ones, before the loop checks whether any loops remain.
3. When loops remain, it always sends a model request, calling
   `(context-event BeforeRequest)` for a token.
4. It runs each returned tool call with `eval` in a `catch`. Nothing checks a
   call before it runs.
5. It appends one `(COMMAND_RETURN cmd result)` per call to
   `&command-batch-results`, where `result` is a string such as
   `"SUCCESS, RETURN: …"`, then calls
   `(context-event (AfterTools token commands results))`.
6. With no loops left it calls `(context-event Idle)` instead.

| Target event | Integration use | Limit |
| --- | --- | --- |
| `(Input message isNew)` | Admit new input once and prepare task-owned host work | Called every iteration; admit only when `isNew`. The frame provider also admits; avoid doing it twice. |
| `Prompt` | Render an already prepared bounded motivational summary | Runs every second when idle; it must not run selection, consume feedback or call providers. |
| `BeforeRequest` | Keep the originating frame with the batch | A frame ID is not a dispatch ticket or invocation identity. |
| `(AfterTools token commands results)` | Record per-command results against the originating frame | Results are strings, not structured statuses, and arrive after every call has already run. |
| `Idle` | Frame mode switching; schedule pending maintenance | Maintenance still needs a dispatch path (section 3). |

There is one active context provider; registering another replaces it. Either
extend the frame provider at the required phases, or install one integration
provider that delegates each frame event exactly once. Test the chosen order.

### File skills

Omega defines `read-file`, `write-file`, `write-file-b64` and `append-file` as
ordinary skills, limited only by the base paths in its security policy file. The
source host instead routes writes to `host/host_files.py`: a canonical
`writable_root`, size limits, symlink refusal, per-root permissions, plan
admission and the policy gate. If the model calls Omega's `write-file`, the
loop's `eval` runs Omega's version and bypasses all of that.

Decide before Stage C: either remove Omega's file skills from the advertised tool
list when the integration is enabled and run the host handlers instead, or keep
Omega's I/O policy as an outer limit and require `writable_root` to sit inside
one of its allowed base paths. Do not redefine `write-file` in a plugin: a second
MeTTa equation adds another result rather than replacing the first, so both
versions would run.

## 3. Decide the execution boundary first

The source installs `configureCoreLoopIngest`, `configureCoreLoopPrepare`,
`configureCoreLoopContext`, `configureCoreLoopCommandSource` and
`configureCoreLoopDispatch`. These let MetaMo supply the selected command,
check it before execution and capture a structured result. Omega's loop has no
equivalent: every iteration asks the model, and every tool call runs at once.

Exact dispatch therefore needs a change to Omega's loop. Choose one option and
record it before Stage C:

1. **Upstream hooks (recommended).** Propose two small hooks in
   `src/loop.metta`: a command source consulted before the model request, which
   can supply a selected command or skip the request, and a check called before
   each `eval`, which can refuse a call and return a structured result. With no
   integration loaded, both default to the current behavior.
2. **Integration-owned loop.** The plugin replaces the `omega` entry point with
   its own loop that reuses Omega's startup, providers, channels and history.
   This avoids an upstream change but forks the loop and must track its changes.
3. **Advisory only.** Keep Omega's loop unchanged and give MetaMo prompt
   influence only. This drops exact command, ticket, policy and budget
   guarantees and is not behavior parity.

Do not imitate a hook by matching the model's text against the selected command,
and do not wrap individual skills.

**Trial result (16 December 2026).** Option 1 was tried on a throwaway branch of
the pinned target. `tests/host_ingress_loop_test.metta` passed all 6 checks on
Omega's loop, matching the Core control run, and the host-selected command ran
without a model request. The loop change was +32/−5 lines. The rest of the
519-line branch was source overlay code that belongs in MetaMo: the dispatch
helpers, relation-evidence frame functions, host helpers and the local test
channel. The model path, the context plugin's provider and IRC were not
exercised.

## 4. Ownership and code reuse

Keep MetaMo as an explicit dependency, pinned to a known revision. A thin Omega
integration plugin initializes and connects it. Do not copy the older host into
Omega to satisfy imports, and avoid two maintained copies of the same logic.

| Responsibility | Owner after migration | Source code to assess |
| --- | --- | --- |
| Motivation state, appraisal, homeostasis and constitutional posture | MetaMo | `core/`, `dynamics/`, `adapter.metta`, `registry.metta`, `mode_layer.metta`, `signals.metta`, `omegaclaw_appraisal.metta`, `homeostasis.metta` |
| Frame storage, focus, admission and related-frame composition | Omega context plugin | Target plugin; source `contexts/` defines the bounded interface to preserve |
| Task ingress, commitments, preparation, continuation and completion | Host integration on Omega APIs | `host/host_ingress.*`, `host/commitments.*`, `host/host_requirements.py`, `host/host_preparation.*`, `host/host_continuation.*`, `host/host_completion.metta`, `task_lifecycle.metta` |
| Candidate eligibility and motivational selection | MetaMo application boundary | `candidate_selection.metta`, `scheduling.metta`, `omegaclaw_decision.metta`, `host/operation_selection.metta` |
| Concrete commands, permissions, execution and callbacks | Omega loop plus the ported dispatch boundary | `host/dispatch.metta`, `host/dispatch.pl`, `host/ticket_dispatch.*`, `host/host_dispatch_config.py`, `host/host_provisioning.*`, `host/host_routes.py`, `budget_accounting.metta` |
| Sandboxed file reads and writes | Host integration | `host/host_files.py`, root bindings in `host/host_dispatch_config.py` |
| Relation verification and evidence | Host integration on the plugin relation backend | `contexts/relation_evidence.metta`, `host/host_relation_verification.metta`, `host/host_relations.pl` |
| Proposal intake, attribution, assessment and adapter feedback | Optional reasoner integration | `reasoners/` |
| Trace records and printing | Existing diagnostics | `trace.metta`, `trace_support.py`, reasoner trace readers |
| Maintenance effects | Host workers | `host/host_maintenance.*`, `host/host_episodes.pl` |
| Persistent motivational state | MetaMo storage on target memory APIs | `persistence.metta`; keep the current encoding |

Classify each old host change as **already provided by Omega**, **required and
missing**, or **obsolete**, and record the replacement API and a regression test.
Port only the second category.

## 5. Establish a reproducible baseline

1. Record MetaMo, PeTTa and dependency revisions, working-tree changes,
   Python/SWI versions and the source host files the launcher uses.
2. Keep existing import audits, test outputs and benchmark exports.
3. Save memory and configuration before any experiment; start migration runs
   with empty memory and output directories.
4. Run pinned Omega unchanged with its mock provider and channel
   (`Autotests/mock/`) and its documented test commands.
5. Separate expected upstream differences from regressions.

Source checks, from the `MetaMo` repository root:

```sh
git rev-parse HEAD
git status --short
python3 scripts/import-resolution-test.py
python3 scripts/run-tests.py
python3 applications/omegaclaw_v1/tests/reasoner_boundary_test.py
python3 applications/omegaclaw_v1/tests/reasoner_benchmark_test.py
bash applications/omegaclaw_v1/tests/adapter_boundary_test.sh
bash applications/omegaclaw_v1/tests/dispatch_boundary_test.sh
bash applications/omegaclaw_v1/tests/commitment_boundary_test.sh
```

These establish the source baseline only. Assertions tied to the old file layout
need deliberate updates later; keep their behavioral obligations.

Create a separate target checkout rather than replacing `repos/OmegaClaw-Core`:

```sh
git clone https://github.com/iCog-Labs-Dev/Omega.git Omega-migration
git -C Omega-migration switch --detach ca386c071f09e0aee60ad67d1782493ad820a26b
git -C Omega-migration switch -c integrate-metamo
```

Install its dependencies in an isolated environment.

## 6. Implement in stages with a working checkpoint after each

### Stage A — imports, plugin loading and explicit startup

Runtime prerequisites found by the trial:

- Omega's Python needs 3.10 or newer (`X | None` annotations). The Python
  embedded in SWI-Prolog through Janus must match; a Janus build against 3.9
  fails when `src/logger.py` is imported.
- `profile/policy.py` imports `py_landlock`, which exists only on Linux. Run
  target tests on Linux or in Omega's Docker image, or leave the policy module
  out of local runs explicitly and record that.
- Omega modules expect `lib_omega`'s import order (`log` and `config` before
  `skills`) and Omega's root on the Python path. Omega's own imports use the
  package name `Omega`, so the resolver must map it as well as the host root.
- `lib_llm` creates an OpenAI client when imported; offline runs must not load it.

Then:

- Add one thin integration plugin entry point using `loadOmegaPlugin`; initialize
  only after the context plugin has enabled frames.
- The resolver's host root is configurable: `scripts/run-omegaclaw.py --host-root`
  or `OMEGACLAW_HOST_ROOT` selects the checkout behind both `OmegaClaw-Core` and
  `Omega` (default `repos/OmegaClaw-Core`). Point it at the Omega checkout and keep
  one audited resolver for tests and normal startup.
- Host-specific MetaMo modules are imported as `(library MetaMoHost <name>)` and
  resolve to `hosts/omega` for a root with `lib_omega.metta`, `hosts/core`
  otherwise. Add a module to both directories rather than branching at runtime,
  which the import audit would not see.
- Confirm function and state visibility across `&plugin-context` in the running
  compiler rather than assuming spaces isolate compiled definitions.
- Reject module-name collisions and never load both old and new
  `frame_relation`. Omega's top-level `lib_nal.metta` and `lib_pln.metta` must
  not collide with the prefixed reasoner engines.
- A disabled integration loads nothing and makes no provider or engine calls.

**Exit:** pinned Omega starts normally without the integration. Enabled startup
loads one frame state and one MetaMo state, with recorded import paths, or
reports the missing capability.

### Stage B — bounded frame publication and native motivation

- Map the target current/root frame and relations to the bounded bundle,
  preserving identities, status, ownership, policies and resource fields.
- The relation-evidence functions (`cfv2-get-relations-with-evidence`,
  `cfv2-record-relation-evidence` and their helpers) now live in MetaMo's
  `contexts/relation_evidence.metta`. The target frame plugin must provide the
  raw accessor `cfv2-relations-of`; without it the bundle and policy output are
  empty. It should also read the two hooks `&cfv2-relation-filter` and
  `&cfv2-init-hook`; without them composition keeps refuted relations and frame
  initialization leaves old evidence in place. `cfv2_compose_frame_relations` in the plugin's `frame_relation.py`
  takes an extra `current_frames_repr` argument; test doubles must accept it.
- In the `Input` event, admit new input once and open or refresh its commitment.
- Apply observed outcomes, prepare host work, then publish one snapshot for mode
  evaluation and candidate selection, keeping native candidate order.
- In the `Prompt` event, only read the prepared summary.

**Exit:** source and target fixtures agree on admitted candidates, selected
native operation and state transitions after normalizing ephemeral IDs. Repeated
idle `Prompt` rendering changes nothing.

### Stage C — exact command selection and guarded dispatch

Implement the option chosen in section 3.

- Carry the selected command and its ticket as data; the model never has to
  reproduce it.
- Only one of the model's tool batch and MetaMo's selected operation executes
  for a turn; reject extra or unrelated calls.
- Check ownership, command identity, policy and resources before execution;
  reserve once and settle against the observed outcome.
- Route file skills as decided in section 2.
- Capture each structured result with its session, frame, operation and ticket
  before the next call; derive `AfterTools` strings from it, not the reverse.
- Keep target tool-call IDs; a native selected operation gets no invented ID.

**Exit:** denied or stale operations have no effect; valid operations run once;
duplicate callbacks settle once; multi-call batches cannot bypass the selected
operation or the writable root.

### Stage D — completion and ordinary conversation

- Preserve confirmed, failed and uncertain send outcomes; a queued send does not
  complete the frame.
- Record results against the originating frame even if a tool changes focus,
  coordinating with the frame provider's `AfterTools` so nothing applies twice.
- Exercise greetings, clarification, file reads and writes, relation questions,
  failure, cancellation and replacement through the target loop.
- Idle iterations must not resend content or call providers without admitted work.

**Exit:** ordinary tasks complete without repeated responses, uncertain
execution stays visible, and the commitment limitations in section 1 behave as
in the source (or as fixed there).

### Stage E — optional reasoners, assessment and influence

- Reconnect bounded facts at the pre-selection point and optional mode advice at
  the pre-mode point, both on the published snapshot.
- Keep proposal validators and identities, including the `llm` source and
  `llm-motivational-proposal` adapter.
- Start in shadow mode, then enable assessment, learning and influence
  separately; influence stays zero until evidence and configuration justify it.
- Unsupported or uncertain predictions stay ungraded.

**Exit:** native and zero-influence selections match; NARS/PLN derive proposals
through the target cycle; feedback delivery is automatic and idempotent.

### Stage F — maintenance, persistence and traces

- Reconnect pending-work publication and the Sleep workers (memory rent,
  recharge accounting, episode replay) and Rumination evidence restructuring
  through the dispatch path, including session-owned Sleep work without a frame.
- Keep policy gates, bounded batches, preemption, and no double application of
  homeostasis or decay. Compression and re-encoding stay unavailable.
- Adapt motivational save/restore on empty target memory first. Restored values
  never restore sessions, frame IDs or tickets as execution authority.
- Keep structured traces; printing changes no state.

**Exit:** maintenance effects and save/restore round-trips pass; printing
invokes no providers, engines or handlers.

### Stage G — migrate the harness to the target runtime

- Keep scenario/result formats, process isolation, outcome checks and the
  exporter; replace old host fixtures and launcher resolution.
- Shared fixtures must load Omega as a set and replace whole modules for
  doubles. Omega's `remember`, `query` and `receive` add equations beside a
  fixture's definitions instead of replacing them, and `configure` adds an
  equation on every call, so configuring a key twice yields two values.
- Give every child process private configuration, memory, history, provider and
  channel settings.
- Compare old/new native runs, then target native, NARS/PLN shadow and
  zero-influence runs with matched inputs and limits.
- Keep failures as results; never fill missing target evidence with source output.

**Exit:** repeatable comparisons run through the target loop with complete
causal artifacts.

## 7. Required regression matrix

Extend existing tests where they still apply, and add target coverage beside
`tests/src_context_plugin.metta`, `tests/src_context_tools.metta`,
`tests/test_frame_provider_integration.py` and the history-pruning tests.

| Case | Required observation |
| --- | --- |
| Plain Omega, integration absent | Existing host behavior; no MetaMo initialization |
| Enabled integration with disabled/broken frames | Startup refused; no partial execution |
| Reasoner disabled | No engine calls; native motivation and dispatch work |
| New input and idle iterations | One admission per input; idle `Prompt` rendering changes nothing |
| Valid selected command | Exact retained command/ticket; actual effect and callback |
| Extra, denied or stale tool call | No effect; no replacement ticket rescuing stale advice |
| Model calls Omega's `write-file` directly | Refused or routed to the host handler; nothing written outside the root |
| Write plan | Writes inside the root only; episodes keep paths, not content |
| Frame switch during tool batch | Result recorded against the originating frame |
| Duplicate callback or retry | One settlement, one lifecycle update, one feedback application |
| Timeout or uncertain result | Explicit uncertainty; reservations kept when consumption is unknown |
| Unsupported request, then plain input | Matches the source baseline (section 1) |
| Empty/stale reasoner intake | Native operation preserved |
| Shadow and zero influence | Same native selection and tie order |
| Unsupported prediction | Ungraded, with reason; unchanged reliability |
| Sleep without a task frame | Only session-owned maintenance; no invented frame |
| Compression or re-encoding requested | Reported unavailable |
| Restart and old snapshot copy | Motivational values restored; no stale execution authority |
| Reversed benchmark run order | No state leakage between runs |
| Offline fixture with Omega memory and channel modules | Doubles replace the modules; no second equation reaches a provider or network |
| Configuration key set twice | One value |
| Startup on Python 3.9 or without Landlock | Explicit refusal naming the missing requirement |

## 8. Commit strategy, rollback and completion

Use small commits by responsibility: dependency resolution, context publication,
the loop hooks, dispatch boundary, file routing, lifecycle, reasoner connection,
maintenance and harness. Keep behavior fixes separate from moves.

For every stage keep the revision, configuration, test output, import paths and
representative traces. When a stage fails, return to the last passing checkpoint
in a fresh process with the preserved memory and configuration; do not downgrade
a mutated target data store in place.

Migration is complete when:

- Enabled execution uses Omega's startup, context plugin and loop (with the
  chosen hooks), without importing the old host loop or frame store.
- Native behavior and the operation, ticket, policy, budget and writable-root
  guarantees pass the regression matrix with real effects.
- Reasoners remain optional and independently configurable.
- Supported maintenance and persistence work, and unavailable capabilities are
  reported rather than simulated.
- Offline comparisons use the same target connection as ordinary operation.
- Setup, opt-in behavior and limitations are documented for another developer.

After offline parity, run a bounded live smoke test on a private channel before
switching normal deployments to the new host.

## 9. Reference target sources

Pinned to the inspected target revision:

- [Context plugin behavior and activation](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/plugins/context/README.md)
- [Context plugin lifecycle implementation](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/plugins/context/context.metta)
- [Frame state and operations](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/plugins/context/contextframe.metta)
- [Context-provider boundary](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/src/context_provider.metta)
- [Runtime loop and tool execution](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/src/loop.metta)
- [File skills and I/O policy](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/src/skills.metta)
- [Tool dispatch internals](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/docs/reference-internals-tool-dispatch.md)
- [Plugin API and loading rules](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/docs/reference-plugin-api.md)
- [Configured plugins](https://github.com/iCog-Labs-Dev/Omega/blob/ca386c071f09e0aee60ad67d1782493ad820a26b/config/plugins.yaml)
