#!/usr/bin/env bash
set -euo pipefail
python3 - "$(dirname "$0")/../../../.." <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1]).resolve()
loop = (root / 'repos/OmegaClaw-Core/src/loop.metta').read_text()
startup = (root / 'MetaMo/applications/omegaclaw_v1/run.metta').read_text()
assert loop.index('(ctx-maintain-frame)') < loop.index('($_ (coreLoopPrepare))') < loop.index('($prompt (if')
# Startup enters the loop only after host startup succeeds.
assert startup.index('!(initMetaMoDispatch)') < startup.index('(initializeHostStartup)') < startup.index('(True (motivatedOmegaclaw))')
assert '(eval $s)' not in loop
assert loop.count('(receive)') == 1
assert '($received (repr (receive)))' in loop
assert '(coreLoopIngestReceived $msg $received)' in loop
host_startup = (root / 'MetaMo/applications/omegaclaw_v1/host/host_startup.metta').read_text()
assert '(configureCoreLoopIngest ingestHostMessage True)' in host_startup
assert '(coreLoopDispatchCommand $dispatchTicket $s)' in loop
assert '($admittedCommands (coreLoopCommands $sexpr))' in loop
assert '(let $s (superpose $admittedCommands)' in loop
assert '(coreLoopDispatchCommand $dispatchTicket (quote (switch-mode)))' in loop
assert '(if (== (get-state &cfv2-root-mode) Fast) (switch-mode)' not in loop
assert loop.index('($dispatchTicket (coreLoopDispatchBegin))') < loop.index('(coreLoopResponseForPlan (quote $commandPlan)')
assert '(coreLoopCommandPlan)' in loop
assert loop.index('(recordDispatchFailure $R)') < loop.index('(py-call (helper.normalize_string $R))')
assert startup.index('!(initMetaMoDispatch)') < startup.index('(True (motivatedOmegaclaw))')
PY

# Concrete admission precedes scheduling and scoring; the Core adapter carries
# the captured ticket rather than asking for a new one after selection.
python3 - "$(dirname "$0")/.." <<'PYCODE'
from pathlib import Path
import sys
app=Path(sys.argv[1])
bridge=(app/'bridge.metta').read_text()
assert bridge.index('admitCapturedOperations $bundle') < bridge.index('scheduleAdmittedActions (getSignals) $candidatePool') < bridge.index('runMetaMoCycleDefault')
adapter=(app/'host'/'dispatch.metta').read_text()
assert 'configureCoreLoopDispatch selectedHostTicket dispatchSelectedHostCommand' in adapter
assert 'configureCoreLoopCommandSource selectedHostCommandPlan' in adapter
PYCODE
