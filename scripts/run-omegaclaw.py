#!/usr/bin/env python3
"""Launch or audit v1 with one explicit PeTTa workspace; never search PATH for petta."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import subprocess
import sys

REPO = Path(__file__).resolve().parent.parent


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("entry", type=Path, help="MeTTa entry file, relative to the caller")
    parser.add_argument("--workspace", type=Path, default=REPO.parent)
    parser.add_argument("--runtime-dir", type=Path,
                        help="Isolated runtime working directory; source resolution still uses --workspace")
    parser.add_argument("--audit", action="store_true", help="Resolve imports without executing code")
    parser.add_argument("--report", type=Path, help="Write import edges and physical source paths as JSON")
    parser.add_argument("--host-config", type=Path,
                        help="Trusted v1 command/policy JSON; bound once to the first active frame")
    parser.add_argument("--host-root", type=Path, default=os.environ.get("OMEGACLAW_HOST_ROOT") or None,
                        help="Host checkout behind the OmegaClaw-Core and Omega packages; defaults to "
                             "OMEGACLAW_HOST_ROOT, then <workspace>/repos/OmegaClaw-Core")
    args, runtime_args = parser.parse_known_args()
    workspace = args.workspace.expanduser().resolve()
    entry = args.entry.expanduser().resolve()
    host = Path(args.host_root or workspace / "repos/OmegaClaw-Core").expanduser().resolve()
    for path in (workspace / "src/metta.pl", workspace / "lib/lib_import.metta", host / "src/loop.metta", entry):
        if not path.is_file():
            parser.error(f"Required source is missing: {path}")
    report = str(args.report.resolve()) if args.report else "-"
    command = [
        "swipl", "--stack_limit=8g", "-q", "-s", str(REPO / "scripts/petta-imports.pl"),
        "--", str(workspace), str(REPO), str(host), str(entry),
        "audit" if args.audit else "run", report, "-s", *runtime_args,
    ]
    # Preserve the normal runtime cwd unless an isolated run explicitly supplies one.
    # Nested launches inherit the resolved host root, not a relative or overridden value.
    environment = {**os.environ, "OMEGACLAW_HOST_ROOT": str(host)}
    # Omega's Python imports its own package as src.*, as when it runs from its root.
    if (host / "lib_omega.metta").is_file():
        environment["PYTHONPATH"] = os.pathsep.join(filter(None, (str(host), os.environ.get("PYTHONPATH"))))
    if args.host_config:
        config = args.host_config.expanduser().resolve()
        if not config.is_file():
            parser.error(f"Host configuration is missing: {config}")
        environment["OMEGACLAW_HOST_CONFIG"] = str(config)
    return subprocess.call(command, cwd=args.runtime_dir.resolve() if args.runtime_dir else workspace,
                           env=environment)


if __name__ == "__main__":
    sys.exit(main())
