"""Check the MetaMo Linux runtime: Janus Python, the workspace and Omega's policy.

Landlock enforcement is a warning unless REQUIRE_LANDLOCK=1, since some kernels
(the tested Docker Desktop kernel included) are built without Landlock. Only a
kernel without Landlock is downgraded; any other policy test failure fails.

Example, inside the container:
    python3 /opt/metamo-runtime/check_runtime.py
prints one line per check and exits with status 1 when a required check fails.
"""
import os
import re
import subprocess
import sys
from pathlib import Path

MINIMUM_PYTHON = (3, 10)
WORKSPACE = Path(os.environ.get("WORKSPACE_DIR", "/workspace"))
OMEGA = Path(os.environ.get("OMEGA_DIR", "/omega"))
OMEGA_REQUESTED = "OMEGA_DIR" in os.environ
REQUIRE_LANDLOCK = os.environ.get("REQUIRE_LANDLOCK") == "1"
WORKSPACE_FILES = ["run.sh", "src/metta.pl", "lib/lib_import.metta", "MetaMo/scripts/run-omegaclaw.py",
                   "repos/OmegaClaw-Core/src/loop.metta", "repos/petta_lib_chromadb/lib_chromadb.metta"]
LANDLOCK_PROBE = """
from py_landlock import LandlockNotAvailableError, get_abi_version
try:
    print("ABI", int(get_abi_version()))
except LandlockNotAvailableError as error:
    print("unavailable:", error)
"""


# Runs a command with Omega's root importable; a missing program or a timeout
# becomes a failed result instead of an exception.
# Example: run(["swipl", "--version"]).returncode -> 0
def run(command: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess:
    env = {**os.environ, "PYTHONPATH": str(OMEGA)}
    try:
        return subprocess.run(command, cwd=cwd, env=env, capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as error:
        return subprocess.CompletedProcess(command, 1, "", str(error))


# The line that best explains a result: stderr first when the command failed.
# Example: detail(failed_result) -> "ModuleNotFoundError: No module named 'yaml'"
def detail(result: subprocess.CompletedProcess) -> str:
    streams = [result.stderr, result.stdout] if result.returncode else [result.stdout, result.stderr]
    lines = next((text.strip().splitlines() for text in streams if text.strip()), [])
    return lines[-1] if lines else "no output"


# The Python embedded by SWI-Prolog must be 3.10 or newer; the shell's does not count.
# Example: janus_python() -> (True, "3.11.2")
def janus_python() -> tuple[bool, str]:
    goal = "use_module(library(janus)), py_call(platform:python_version(), V), write(V)"
    result = run(["swipl", "-q", "-g", goal, "-t", "halt"])
    version = re.fullmatch(r"(\d+)\.(\d+)\.\d+", result.stdout.strip())
    if result.returncode or not version:
        return False, detail(result)
    return (int(version[1]), int(version[2])) >= MINIMUM_PYTHON, version[0]


# The mounted workspace must hold PeTTa, MetaMo and the repositories the import resolver maps.
# Example: workspace_layout() -> (False, "missing repos/petta_lib_chromadb/lib_chromadb.metta")
def workspace_layout() -> tuple[bool, str]:
    missing = [name for name in WORKSPACE_FILES if not (WORKSPACE / name).is_file()]
    return not missing, f"missing {', '.join(missing)}" if missing else str(WORKSPACE)


# Loads profile/policy.py the way Omega does: as module "policy", Omega root on the path.
# Example: omega_policy_module() -> (True, "loaded from /omega/profile/policy.py")
def omega_policy_module() -> tuple[bool, str]:
    code = "import policy; print('loaded from', policy.__file__)"
    result = run([sys.executable, "-c", code], cwd=OMEGA / "profile")
    return result.returncode == 0, detail(result)


# Asks the kernel for its Landlock ABI version. Only a kernel without Landlock
# gives "Unavailable"; any other probe error is "Failed".
# Example: landlock_status() -> ("Unavailable", "unavailable: Landlock syscalls ...")
def landlock_status() -> tuple[str, str]:
    result = run([sys.executable, "-c", LANDLOCK_PROBE])
    output = result.stdout.strip()
    if result.returncode:
        return "Failed", detail(result)
    return ("Available" if output.startswith("ABI ") else "Unavailable"), output


# Omega's policy tests demand Landlock, so passing them proves enforcement.
# Example: omega_policy_tests() -> (True, "8 passed in 0.21s")
def omega_policy_tests() -> tuple[bool, str]:
    command = [sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider", "test_policy.py"]
    result = run(command, cwd=OMEGA / "profile")
    return result.returncode == 0, detail(result)


# Prints one check line; returns False only when a required check failed.
# Example: report("workspace", True, (True, "/workspace")) prints "PASS workspace /workspace".
def report(name: str, required: bool, outcome: tuple[bool, str]) -> bool:
    passed, text = outcome
    status = "PASS" if passed else ("FAIL" if required else "WARN")
    print(f"{status} {name} {text}")
    return passed or not required


# Omega's checks: the policy module, then Landlock, then the policy tests when Landlock exists.
# Example: omega_checks() -> [True, True] after "WARN landlock ..." on a kernel without it.
def omega_checks() -> list[bool]:
    if not (OMEGA / "profile/policy.py").is_file():
        required = OMEGA_REQUESTED or REQUIRE_LANDLOCK
        return [report("omega-checkout", required, (False, f"no profile/policy.py under {OMEGA}"))]
    results = [report("omega-policy-module", True, omega_policy_module())]
    status, text = landlock_status()
    results.append(report("landlock", REQUIRE_LANDLOCK or status == "Failed", (status == "Available", text)))
    if status == "Available":
        results.append(report("omega-policy-tests", True, omega_policy_tests()))
    return results


# Example: main() -> 0 when every required check passes.
def main() -> int:
    results = [
        report("janus-python", True, janus_python()),
        report("workspace", True, workspace_layout()),
        *omega_checks(),
    ]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
