# Setting up a matching workspace

This application depends on matching MetaMo, OmegaClaw-Core, PeTTa, and ChromaDB
adapter sources. Use the workspace layout below and the common launcher. The
recorded commit hashes alone are not enough to reproduce the older runs: some
required changes were local working-tree files.

The latest compatibility notes come first. Dated sections preserve the setup and
test evidence from earlier runs; they are not a clean-install lock file.

**Omega checkout with integration hooks, 25 December 2026:** clone
`https://github.com/iCog-Labs-Dev/Omega` into `repos/Omega` and use local branch
`feat/metamo-hooks` at `37000aa`, on top of `ca386c0`. It adds four commits,
each generic and meant for an upstream proposal: `237745a` loop hooks
(`src/loop_hooks.metta`, registered in `lib_omega.metta`), `ef3dc1c` the main
loop calling them (host-selected commands without a model request, refusal of an
unknown command plan, `maxSessionCycles`), and `2710f33` the context plugin's
relation filter and frame-init hooks (`&cfv2-relation-filter`,
`&cfv2-init-hook`, `cfv2-relations-of`), and `37000aa` a `configure` that
replaces an earlier definition, so a key keeps one value when a module
initializes twice. Plain Omega behaves as before when nothing registers:
Omega's own MeTTa tests give identical results before and after in
`omega_runtime/`, and the new `tests/src_loop_hooks.metta`,
`tests/src_context_relation_hooks.metta` and `tests/src_config.metta` checks pass. The branch has no remote yet;
push it to a fork before relying on it from another machine. Select it with
`--host-root repos/Omega` (Linux runtime only: Omega needs Python 3.10+).

**MetaMo-owned pieces moved out of Core, 24 December 2026:** the ticketed
dispatch ledger, host helpers, classifiers and snapshot parser, relation
evidence and the local channel now live in MetaMo (`host/ticket_dispatch.*`,
`host/host_helpers.py`, `host/provider_classifiers.py`,
`host/persistence_helpers.py`, `contexts/relation_evidence.metta`,
`host/local_channel.py`). Use Core `feat/metamo-host-overlays` at `ee0a732` with
MetaMo at `9374bf2` or later. Moves were committed in pairs, so a Core revision
works with the MetaMo revision committed beside it; do not use Core `1ada000` on
its own (`2025606` restores once-only standalone dispatch). What remains in
Core's overlay is generic: loop hooks with plain-Core dispatch defaults, the
`&cfv2-relation-filter` and `&cfv2-init-hook` hooks, the relation accessors, IRC
observable sends, provider configuration, the Janus embedding fix, and small
fixes. Still to replace with proper extension points: the hard-coded `local`
branches in `src/channels.metta`, and the autonomous frame-creation restriction
in `src/context.metta`, which needs a host policy hook.

**Core overlays committed, 13 December 2026:** the OmegaClaw-Core changes v1
requires are committed on Core branch `feat/metamo-host-overlays` (head
`a522fda`), on top of `8cabe49`:

| Commit | Files |
| --- | --- |
| `dadd4d7` | `src/dispatch.metta`, `src/dispatch.pl`, `src/loop.metta`, `Autotests/dispatch/` |
| `64f82b1` | `channels/irc.py`, `channels/local_channel.py`, `src/channels.metta` |
| `af0816c` | `lib_llm_ext.py`, `src/helper.py`, `src/frame_relation.py`, helper/provider/live Autotests |
| `a522fda` | `src/context.metta`, `src/memory.metta`, `src/skills.metta` |

Check out that branch in `repos/OmegaClaw-Core`. The branch has no remote yet;
push it before relying on it from another machine. `memory/history.metta` is a
runtime session log and is not part of the overlays.

**Shared `norm` restored, 13 December 2026:** `MetaMo/core/helper.metta`
defines `norm` again. The application-local `helpers.metta` and the seven
`tests/shared_core/` wrappers that supplied it are removed; the shared core,
dynamics and main tests now pass when run directly. Older sections below that
mention those wrappers describe earlier baselines.

**Direct host command input, 2 November 2026:** deploy matching Core
`src/dispatch.metta` and `src/loop.metta` with v1's dispatch/operation-selection
changes. `configureCoreLoopCommandSource` lets the host supply the already
selected command as data; empty selections skip command generation entirely.
Standalone Core keeps its model source. Older Core lacking this hook is rejected
by enabled v1 startup. Existing final checks, accounting and outcome ownership
remain mandatory. Restart the interpreter to load these changes; see
[direct command input](DISPATCH.md#direct-host-command-input).

**Automatic correction/resume (automatic correction capture and fresh retry tickets), 26 October 2026:** requires matching Core
`src/loop.metta` and `src/dispatch.metta` overlays. The loop retains original
received text alongside its legacy sanitized text; the optional two-argument
`configureCoreLoopIngest` API lets v1 startup opt into original text for strict
correction JSON. Existing one-argument configuration remains legacy-compatible.
Deploy these with v1's `host_startup.metta`, lifecycle and dispatch-hook changes;
older Core sources cannot support the automatic polling-loop correction path.
See `CONTINUATION.md#automatic-correction-capture-and-fresh-retry-tickets`.

The [live mode-transition verification](LIVE_MODES.md) additionally requires
Core's updated `src/skills.metta`: pre-open file unavailability returns
`(Error read-file FileUnavailable)`, allowing real observed failure signals.
Post-check exceptions retain uncertain dispatch semantics. This supersedes the
older missing-file behavior recorded in the historical live-cycle report.

**Current bounded live profile:** [LIVE_SETUP.md](LIVE_SETUP.md) records the
24 September 2026 real-provider, memory, local-channel and read-handler setup
verification. Its Janus-observed package versions and source fingerprints
supersede the live-readiness uncertainty below for that specific profile.
The older offline reconstruction remains historical; neither is a clean-install lock.

Refreshed 21 September 2026. The revisions plus source overlays below were
reconstructed in a separate temporary workspace and verified offline. Commits
alone do not reproduce this baseline yet. This is not a live-runtime,
full-repository, or clean Python installation compatibility claim.

## Source revisions

| Component | Exact commit | Workspace-relative location |
| --- | --- | --- |
| Workspace PeTTa fork | `0576ffb6ec05c5bca04b668afe2c8085ad3dc420` | `.` |
| MetaMo | `7ec0f78ccfc7c275fe0e090ffbf24b7cd97e1605` | `MetaMo/` |
| OmegaClaw-Core | `8cabe49da4010dd981150dec1b6b3f25b3153035` | `repos/OmegaClaw-Core/` |
| petta_lib_chromadb | `456385457e4e99ee049c2c0966988a6cd7ff3705` | `repos/petta_lib_chromadb/` |

The workspace commit records MetaMo gitlink
`d20dc5d4f408c214d232b099266378fed0f58d6c`. Select the MetaMo revision above
explicitly; recursive checkout of the workspace commit is insufficient.
PeTTa compiler sources are unchanged. Application-local `helpers.metta`, its
composition import, seven shared-core wrappers, and runner-hardening tests are
already in the recorded MetaMo commit.

## Local source changes required for these runs

Preserve these files from the assessed workspace as well as the commits.
Paths in this table are relative to their component checkout.

| Component | Files and status | Purpose |
| --- | --- | --- |
| MetaMo | `scripts/run-tests.py` (modified) | Workspace selection, v1 routing, failure detection, timeout cleanup. |
| MetaMo | `scripts/run-omegaclaw.py`, `scripts/petta-imports.pl` (untracked) | Canonical package roots, source-relative imports, one-time loading, auditing. |
| MetaMo | `scripts/import-resolution-test.py` (untracked) | Eight import/launcher regressions. |
| MetaMo | `test.sh` (modified; retired 13 December 2026) | Alternate test entry point routes v1 through the common launcher; not used for the focused suite below. Use `scripts/run-tests.py`. |
| Core | `src/loop.metta` (modified), `src/dispatch.metta`, `src/dispatch.pl` (untracked) | Session dispatch integration, revalidation, replay protection. The live loop itself is not exercised by this offline baseline. |
| Core | `Autotests/dispatch/dispatch_test.pl` (untracked) | Standalone host dispatch regression source. |

SHA-256 fingerprints of copied overlays, relative to the workspace:

```text
3e0937d54d44b19d5dd69ce0b9ac890a589d461e6ea1a1226e24e33ced82293b  MetaMo/scripts/run-tests.py
fc97fe0e9a3cba378f6741fc4caf424f869aa49aa4c5c8b4730786e51f88423e  MetaMo/scripts/run-omegaclaw.py
b5380ed9da3814a91c602c6cf36335be33073f2cabbf6faece7c7d5fc5e05cf6  MetaMo/scripts/petta-imports.pl
49b216d05620851afd2d7f40cd08eb593132b48c15e1a8f8323f62b23c28170d  MetaMo/scripts/import-resolution-test.py
63dea94b79b1228500be77769798401f8c3e09ec454a0b28cc43f0b5a6b02125  MetaMo/test.sh
cdfa80997d07e8d41a2fdd21889b410d6456cd819cd431d2a77203f93dbe1b5a  repos/OmegaClaw-Core/src/loop.metta
c1f4649bc4ba2e18d02ca85f17fdee1a10e302328bb65def5756f5907c817366  repos/OmegaClaw-Core/src/dispatch.metta
1c75249cbc7b005c26b1ccc232903d5dbf63cda96f49422d124ec810f3e78a54  repos/OmegaClaw-Core/src/dispatch.pl
ddc6e591c4f69463088dd588d4c490ee97f08893d8078622ade9b139ad790fc3  repos/OmegaClaw-Core/Autotests/dispatch/dispatch_test.pl
```

Hashes identify content; they do not distribute the uncommitted files.
Reconstruction requires the assessed working tree or copies of these overlays.
Commit or package them before treating this as a portable release baseline.
The MetaMo `.gitignore` change, workspace Chroma database modification,
top-level notes/tests, and ChromaDB `__pycache__/` were not copied and are not
prerequisites for the verified offline commands.

## Supported layout and launcher

```text
<workspace>/
├── run.sh
├── src/                         # PeTTa compiler
├── lib/                         # lib_import, lib_nars, lib_pln
├── MetaMo/
│   ├── core/
│   ├── scripts/                 # launcher, import loader, test runner
│   └── applications/omegaclaw_v1/
└── repos/
    ├── OmegaClaw-Core/          # separate host lib_nal/lib_pln rules
    └── petta_lib_chromadb/
```

The assessed workspace is `/Users/nahomsenay/Hyperclaw-Metamo-Fork`.
Use `MetaMo/scripts/run-omegaclaw.py`; see [COMPOSITION.md](COMPOSITION.md).
Its default compiler workspace is MetaMo's parent. `--workspace` can select
another compiler checkout containing `lib/` and `repos/`; MetaMo imports always
target the checkout containing the launcher. Relative imports resolve against
their source file. Native `run.sh` does not provide the same one-time loading
guarantees. Do not substitute the unqualified `petta` wrapper, which may select
a different compiler checkout.

The host checkout behind the `OmegaClaw-Core` and `Omega` import packages is
`repos/OmegaClaw-Core` by default. `--host-root PATH` or `OMEGACLAW_HOST_ROOT`
selects another, such as an Omega checkout; the launcher refuses a root without
`src/loop.metta`. Both package names always resolve to the same root, so MetaMo's
imports and Omega's own imports load one copy of each host file.

Host-specific MetaMo modules live in `hosts/core` and `hosts/omega` and are
imported as `(library MetaMoHost <name>)`. The launcher selects `hosts/omega`
when the host root contains `lib_omega.metta` and `hosts/core` otherwise, so the
import audit still sees every edge. Both directories provide `loop_hooks` (Core's
`src/dispatch.metta` or Omega's `src/loop_hooks.metta`) and the offline test
modules `test_host_set`, `test_host_checks` and `test_frame_skills`. For an Omega
root the launcher also puts the root on `PYTHONPATH`, because Omega's Python
imports its own package as `src.*`; the Omega test set checks that `src`
resolves to that root before loading it.

Offline tests run against Omega in `omega_runtime/`, for example:

```sh
omega_runtime/run.sh sh -c 'cd MetaMo && python3 scripts/run-omegaclaw.py \
  --host-root /workspace/repos/Omega applications/omegaclaw_v1/tests/offline_fixtures_test.metta'
```

On 25 December 2026, 18 of the 22 tests that use the shared offline fixtures
without channels or the host loop passed against Omega. The other four stop at a
known host difference: `native_read_failure_test`, `host_dispatch_config_test`
and `operation_selection_test` expect Core's typed
`(Error read-file FileUnavailable)` for a missing file, which Omega's `read-file`
does not return until MetaMo owns the file skills on Omega; and
`relation_verification_test` uses string frame IDs, while Omega's frame tools
read IDs as symbols. Tests that import channels, the host loop or IRC remain
Core-only.

## Runtime and dependency limits

The refreshed checks used SWI-Prolog `9.2.9` on `x86_64-darwin`, shell Python
`3.9.6`, and Janus embedded Python `3.9.6` with NumPy `1.26.4`. NumPy differs
from the historical 13 September environment (`2.0.2`). These are observed
versions, not an installation lock. No channel credentials or external services
were used. Live provider packages were not validated in this refresh.

MetaMo's requirements list unpinned `numpy`, `google-genai`, and `dotenv`.
The recorded Core revision declares:

```text
janus-swi
torch==2.12.1
chromadb==1.5.9
openai==2.38.0
uagents==0.25.1
transformers==5.8.0
sentence-transformers==5.5.1
import-kb==0.1.8
py-landlock==0.1.1
pyyaml==6.0.3
ddgs==9.14.4
```

These declarations were not installed or validated together. The ChromaDB
adapter imports `chromadb` without its own requirements file. A complete Python
lock and clean live installation remain follow-up work. Check the Python
embedded by SWI-Prolog, not only the shell interpreter.

## Linux runtime for Omega

Omega needs Janus on Python 3.10 or newer, and its security policy imports
`py_landlock`, which only loads on Linux. `omega_runtime/` provides a container
for both: SWI-Prolog `10.0.2` from the official image, with Janus embedding
Debian's Python `3.11.2`, and the packages in `omega_runtime/requirements.txt`.
Embedding packages and `uagents` are left out, so the image serves offline tests,
not live runs.

Sources are mounted, never copied. `omega_runtime/run.sh` builds the image,
mounts the workspace root at `/workspace` (the container's working directory)
and, when `OMEGA_DIR` is set, an Omega checkout read-only at `/omega`. From
`MetaMo/applications/omegaclaw_v1`:

```sh
omega_runtime/run.sh                                    # runtime checks
OMEGA_DIR=/path/to/Omega omega_runtime/run.sh           # adds Omega's policy checks
REQUIRE_LANDLOCK=1 OMEGA_DIR=/path/to/Omega omega_runtime/run.sh
omega_runtime/run.sh sh -c 'cd MetaMo && python3 scripts/run-tests.py --root applications/omegaclaw_v1 --exclude repos --jobs 6 --timeout 600'
```

The checks confirm Janus's Python version, the workspace layout, and that
Omega's `profile/policy.py` loads the way Omega loads it. They then ask the
kernel for Landlock. When it is present, Omega's own `profile/test_policy.py`,
which demands Landlock, must pass. When it is absent, the check is a warning,
unless `REQUIRE_LANDLOCK=1` makes it required. Setting `OMEGA_DIR` to a
directory without `profile/policy.py` fails, and so does any Landlock probe
error other than an unsupported kernel. The tested Docker Desktop kernel
(`6.10.14-linuxkit`) reports `CONFIG_SECURITY_LANDLOCK is not set` in
`/proc/config.gz`; use a Linux host or CI runner with a Landlock-enabled kernel
to show enforcement.

Commands run as the calling user. The suite above passed all 84 test files in
the container on 24 December 2026, matching the macOS run. SWI-Prolog 10
implements `halt/1` by throwing `unwind(halt(Status))`, so
`scripts/petta-imports.pl` calls `halt/1` outside its `catch/3`; inside it,
every run exited with status 1.

## Recreate the recorded workspace

The following uses local repository histories and the nine overlay files above.
It creates a new temporary workspace without modifying the source or fetching
dependencies. Adjust `baseline_source` if it has moved and verify overlay hashes
before using a newer working tree. This reconstructs source, not installed
Python/SWI-Prolog dependencies.

```bash
set -e
baseline_source=/Users/nahomsenay/Hyperclaw-Metamo-Fork
baseline_parent=$(mktemp -d /private/tmp/metamo-baseline.XXXXXX)
baseline_workspace="$baseline_parent/workspace"
git clone --quiet --no-hardlinks "$baseline_source" "$baseline_workspace"
git -C "$baseline_workspace" checkout --quiet --detach 0576ffb6ec05c5bca04b668afe2c8085ad3dc420
git clone --quiet --no-hardlinks "$baseline_source/MetaMo" "$baseline_workspace/MetaMo"
git -C "$baseline_workspace/MetaMo" checkout --quiet --detach 7ec0f78ccfc7c275fe0e090ffbf24b7cd97e1605
git clone --quiet --no-hardlinks "$baseline_source/repos/OmegaClaw-Core" "$baseline_workspace/repos/OmegaClaw-Core"
git -C "$baseline_workspace/repos/OmegaClaw-Core" checkout --quiet --detach 8cabe49da4010dd981150dec1b6b3f25b3153035
git clone --quiet --no-hardlinks "$baseline_source/repos/petta_lib_chromadb" "$baseline_workspace/repos/petta_lib_chromadb"
git -C "$baseline_workspace/repos/petta_lib_chromadb" checkout --quiet --detach 456385457e4e99ee049c2c0966988a6cd7ff3705
for file in run-tests.py run-omegaclaw.py petta-imports.pl import-resolution-test.py; do
  cp "$baseline_source/MetaMo/scripts/$file" "$baseline_workspace/MetaMo/scripts/$file"
done
for file in loop.metta dispatch.metta dispatch.pl; do
  cp "$baseline_source/repos/OmegaClaw-Core/src/$file" "$baseline_workspace/repos/OmegaClaw-Core/src/$file"
done
mkdir -p "$baseline_workspace/repos/OmegaClaw-Core/Autotests/dispatch"
cp "$baseline_source/repos/OmegaClaw-Core/Autotests/dispatch/dispatch_test.pl" "$baseline_workspace/repos/OmegaClaw-Core/Autotests/dispatch/dispatch_test.pl"
cd "$baseline_workspace"
```

## Verified commands and results

From the reconstructed workspace root:

```bash
python3 MetaMo/scripts/run-tests.py --root MetaMo/applications/omegaclaw_v1 --petta-runner ./run.sh --jobs 2 --timeout 60
python3 MetaMo/scripts/run-omegaclaw.py MetaMo/applications/omegaclaw_v1/tests/minimal_loop_test.metta
bash MetaMo/applications/omegaclaw_v1/tests/run_minimal_loop.sh
python3 MetaMo/scripts/run-omegaclaw.py MetaMo/applications/omegaclaw_v1/tests/reasoner_integration_test.metta
python3 MetaMo/applications/omegaclaw_v1/tests/runner_hardening_test.py
python3 MetaMo/scripts/import-resolution-test.py
bash MetaMo/applications/omegaclaw_v1/tests/adapter_boundary_test.sh
bash MetaMo/applications/omegaclaw_v1/tests/boundary_source_test.sh
bash MetaMo/applications/omegaclaw_v1/tests/commitment_boundary_test.sh
bash MetaMo/applications/omegaclaw_v1/tests/dispatch_boundary_test.sh
```

On 21 September 2026, reconstruction at
`/private/tmp/metamo-baseline.xJQ2Rb/workspace` produced:

| Check | Result |
| --- | --- |
| Focused suite | 33/33 files: 26 v1 tests plus seven shared-core wrappers |
| Standalone minimal demo, direct launcher | 6 assertions, exit 0 |
| Standalone minimal demo, shell wrapper | Same decision/directive and 6 assertions, exit 0 |
| Standalone NARS/PLN integration | 18 assertions, exit 0 |
| Runner hardening | 12 tests passed |
| Import/launcher regressions | 8 tests passed |
| Four shell guards | All exited 0 |

Suite and standalone demo agree on `respond`, score `0.5`, mode `Rumination`,
and the admitted directive targeting `demo-frame`. This is a fixed-score fixture,
not proof of the real execution-feedback initial implementation. The import regressions also check
native context integration (77 assertions) and native minimal/reasoner tests,
including a 64 MiB compiler stack for the latter two.

The shared-core wrappers supply application-local `norm`; direct standalone
shared tests without that helper retain the previously recorded failures.
These results do not cover the full repository. No live channel, restart,
clean dependency installation, or CI run was verified.

## Starting a live run and reading older results

Subsequent offline-service work adds `tests/offline_ingestion_test.metta`,
`tests/offline_services_test.py`, and `tests/fixtures/offline_services/*.py`,
plus the context-before-signals import order in `composition.metta`. These are
not included in the pinned 33-file reconstruction above. The current working
tree passes 34 MeTTa files and six service-double tests; see
[OFFLINE_SERVICES.md](OFFLINE_SERVICES.md) for their scope and commands.

After configuring live dependencies, channel credentials, and trusted host
policies/exact command bindings per [DISPATCH.md](DISPATCH.md):

```bash
OMEGACLAW_AUTH_SECRET=<channel-secret> python3 MetaMo/scripts/run-omegaclaw.py MetaMo/applications/omegaclaw_v1/run.metta IRC_channel="<irc-channel>"
```

This command was not run. It does not provision dispatch policies; absent
configuration produces no-action.

The 13 September baseline used MetaMo `b1d2ce652a3fab1dd05a91a794a6c8e31527f595`.
Its 3-of-11 result, duplicate/import failures, stack growth, timeout decoding
failure, and later 12-file composition result are historical, superseded for
the focused suite by the reconstruction above. CI still specifies upstream
PeTTa `v1.0.2` and lacks the documented host checkout layout; parity remains
unverified. CI changes are deferred at the user's request.


## Continuation helper overlay — 23 September 2026

The bounded continuation slice additionally requires the current Core
`src/helper.py` implementations of `is_result_status_question` and
`task_needs_more_execution`, with
`Autotests/test_helper_lifecycle.py` (five passing tests). The pinned Core commit
above lacks these APIs. Preserve this overlay together with the MetaMo
`host_continuation.metta`, composition, lifecycle, operation-selection and context
projection/accessor changes. Historical reconstruction hashes above do not include
this slice. See [CONTINUATION.md](CONTINUATION.md) for setup and verification.
The current local 43-file suite passes; live deployment remains unverified.
Superseded: both helpers, with copies of `runtime_context` and
`merge_observed_execution_commands`, now live in MetaMo's `host/host_helpers.py`
and are tested by `tests/host_helpers_test.py`; Core no longer carries them.

## Provider helper overlay — 24 September 2026

MetaMo supplies the v1 helper API: the classifiers in `host/provider_classifiers.py`
and the snapshot parser in `host/persistence_helpers.py`. Core's `lib_llm_ext.py`
keeps only the provider transport. Both model-backed helpers call the host's
`callProvider`, looked up at call time, with the caller's configured provider. A host
provider module declaring `PROVIDES_CLASSIFIERS = True` (the offline test double)
supplies its own classifiers instead; `ASICloud` uses the
existing `ASI_API_KEY` configuration and registered MiniMax model. No alternate
provider or additional key is required by these helpers.

- `executionConfirmationScore(provider, message, active_task)` returns a bounded
  advisory intent score, not execution permission or completion evidence.
- `extractSemantics(provider, message)` validates JSON and emits only canonical
  `signal` records for `user-angry`, `danger`, and `execution-request`. It cannot
  inject arbitrary MeTTa or manufacture host execution observations.
- Malformed model responses produce zero/no semantic evidence. Exceptions from
  the provider dispatcher propagate; helpers do not retry or switch providers.
- `parseMotivosState(raw)` uses no model. It accepts the legacy saved payload,
  quoted memory representation, or actual `[time, document]` query rows and
  returns validated MeTTa text. It rejects malformed, out-of-range, duplicate or
  ambiguous snapshots before restoration. Multiple matching memories remain
  unresolved; this is not latest-version retrieval or durable recovery.

The v1 persistence consumer explicitly parses that text and restores anti-goals
as well as goals, modulators and self metrics. Self-metric replacement evaluates
its old entry before removal, preventing duplicate values on restoration.
These helpers moved from Core into MetaMo on 24 December 2026.

Local checks (no provider requests or credentials):

```bash
python3 MetaMo/applications/omegaclaw_v1/tests/provider_classifiers_test.py
python3 MetaMo/scripts/run-omegaclaw.py MetaMo/applications/omegaclaw_v1/tests/provider_helpers_test.metta
```

Nine Python tests (eight when first recorded) and eight MeTTa assertions pass, including ASICloud routing
with mocked transport, invalid output, and real save/restore through the Python
boundary using the memory adapter's query shape. The boundary fixture supplies
string concatenation and in-memory storage; it does not establish live memory or
channel readiness. Subsequent real MiniMax connectivity and bounded setup
verification are recorded in [LIVE_SETUP.md](LIVE_SETUP.md).

## Native budget overlay — 24 September 2026

The subsequent [live bridge demonstration](LIVE_CYCLE.md) requires the updated
Core `src/context.metta`: `cfv2-default-budget` evaluates late-loaded
`maxOutputToken` and `wakeupInterval` getters before storing budget values.
Otherwise the live host snapshot differs from the bridge's published snapshot
and configured operations are rejected. `tests/native_budget_test.metta`
reproduces the old failure; all 49 focused MeTTa files and Core dispatch tests
pass with the fix. Exact source hashes are retained in the live-cycle report.
