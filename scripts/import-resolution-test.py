#!/usr/bin/env python3
"""Regression checks for the actual v1 launcher, using the selected local compiler."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parent.parent
WORKSPACE = Path(os.environ.get("PETTA_PATH", REPO.parent)).resolve()
LAUNCHER = REPO / "scripts/run-omegaclaw.py"


class ImportResolutionTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="metamo imports ")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def launch(self, entry, *args, cwd=None):
        return subprocess.run(
            [sys.executable, str(LAUNCHER), str(entry), "--workspace", str(WORKSPACE), *args],
            cwd=cwd or self.root, text=True, capture_output=True, timeout=30,
        )

    def test_context_facade_with_native_workspace_runner(self):
        # Do not use the caching launcher here: that would conceal duplicate
        # imports in the facade and leave the user's run.sh invocation broken.
        entry = REPO / "applications/omegaclaw_v1/tests/context_integration_test.metta"
        result = subprocess.run(
            ["sh", str(WORKSPACE / "run.sh"), os.path.relpath(entry, WORKSPACE), "-s"],
            cwd=WORKSPACE, text=True, capture_output=True, timeout=30,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output[-5000:])
        self.assertNotIn("❌", output)
        self.assertEqual(output.count("✅"), 78, output[-5000:])

    def test_native_reasoner_and_minimal_loop_with_bounded_stack(self):
        # Both commands bypass our import cache. The second invokes the same
        # compiler as run.sh with 64 MiB rather than its default 8 GiB stack.
        for name, count in (("minimal_loop_test", 6), ("reasoner_integration_test", 189)):
            entry = REPO / f"applications/omegaclaw_v1/tests/{name}.metta"
            for runner in (["sh", str(WORKSPACE / "run.sh")],
                           ["swipl", "--stack_limit=64m", "-q", "-s",
                            str(WORKSPACE / "src/main.pl"), "--"]):
                with self.subTest(test=name, runner=runner[0]):
                    result = subprocess.run(
                        [*runner, os.path.relpath(entry, WORKSPACE), "-s"],
                        cwd=WORKSPACE, text=True, capture_output=True, timeout=30,
                    )
                    output = result.stdout + result.stderr
                    self.assertEqual(result.returncode, 0, output[-5000:])
                    self.assertNotIn("❌", output)
                    self.assertNotIn("ERROR:", output)
                    self.assertEqual(output.count("✅"), count, output[-5000:])

    def test_nested_relative_imports_and_symlinks_load_once(self):
        nested = self.root / "nested"
        nested.mkdir()
        source = nested / "value.metta"
        source.write_text("(= (uniqueValue) 42)\n")
        (self.root / "alias.metta").symlink_to(source)
        (nested / "module.metta").write_text('!(import! &self "value.metta")\n')
        entry = self.root / "entry.metta"
        entry.write_text('!(import! &self "nested/module.metta")\n'
                         '!(import! &self "alias.metta")\n'
                         '!(test (uniqueValue) 42)\n')
        report = self.root / "imports.json"
        result = self.launch(entry, "--report", str(report))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout.count("✅"), 1, result.stdout)
        edges = json.loads(report.read_text())
        self.assertEqual(sum(e["resolved"] == str(source.resolve()) for e in edges), 2)

    def test_named_imports_do_not_depend_on_cwd(self):
        entry = REPO / "applications/omegaclaw_v1/tests/reasoner_integration_test.metta"
        reports = []
        for index, cwd in enumerate((self.root, REPO, WORKSPACE)):
            report = self.root / f"{index}.json"
            result = self.launch(entry, "--audit", "--report", str(report), cwd=cwd)
            self.assertEqual(result.returncode, 0, result.stderr)
            reports.append(json.loads(report.read_text()))
        self.assertEqual(reports[0], reports[1])
        self.assertEqual(reports[1], reports[2])
        engines = {e["resolved"] for e in reports[0] if e["kind"] == "reasoner_engine"}
        self.assertEqual(engines, {str(WORKSPACE / "lib" / name)
                                  for name in ("lib_nars.metta", "lib_pln.metta")})

    # A minimal host checkout: src/probe.metta prints a marker once per load and
    # defines (hostValue); src/hostenv.py reports the root a runtime inherits.
    # Example: self.fake_host() -> <temp>/host
    def fake_host(self):
        host = self.root / "host"
        (host / "src").mkdir(parents=True)
        (host / "src/loop.metta").write_text("")
        (host / "src/probe.metta").write_text('!(println! "HOST-PROBE-LOADED")\n(= (hostValue) 7)\n')
        (host / "src/hostenv.py").write_text(
            "import os\n\ndef root():\n    return os.environ['OMEGACLAW_HOST_ROOT']\n")
        return host

    # Audits entry and returns {requested import: resolved path} for the entry's own imports.
    # Example: self.audit_imports(entry) -> {"[library,'Omega','./src/probe']": '/tmp/.../probe.metta'}
    def audit_imports(self, entry, *args, env=None):
        report = self.root / "host-imports.json"
        result = subprocess.run(
            [sys.executable, str(LAUNCHER), str(entry), "--workspace", str(WORKSPACE),
             "--audit", "--report", str(report), *args],
            cwd=self.root, text=True, capture_output=True, timeout=30, env=env,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        owner = str(entry.resolve())
        return {edge["requested"]: edge["resolved"] for edge in json.loads(report.read_text())
                if edge["owner"] == owner}

    # Both package names resolve to Core's file when no host root is configured.
    # Example: (library Omega ./src/loop) -> <workspace>/repos/OmegaClaw-Core/src/loop.metta
    def test_host_root_defaults_to_core_for_both_package_names(self):
        entry = self.root / "default-host.metta"
        entry.write_text("!(import! &self (library OmegaClaw-Core src/loop))\n"
                         "!(import! &self (library Omega ./src/loop))\n")
        env = {k: v for k, v in os.environ.items() if k != "OMEGACLAW_HOST_ROOT"}
        loop = str((WORKSPACE / "repos/OmegaClaw-Core/src/loop.metta").resolve())
        self.assertEqual(self.audit_imports(entry, env=env), {
            "[library,'OmegaClaw-Core','src/loop']": loop,
            "[library,'Omega','./src/loop']": loop,
        })

    # --host-root and OMEGACLAW_HOST_ROOT serve both names from one file, loaded once.
    # Example: --host-root <temp>/host -> both imports resolve to <temp>/host/src/probe.metta
    def test_configured_host_root_serves_both_package_names(self):
        host = self.fake_host()
        probe = str((host / "src/probe.metta").resolve())
        entry = self.root / "configured-host.metta"
        entry.write_text("!(import! &self (library OmegaClaw-Core src/probe))\n"
                         "!(import! &self (library Omega ./src/probe))\n"
                         "!(test (hostValue) 7)\n")
        expected = {"[library,'OmegaClaw-Core','src/probe']": probe, "[library,'Omega','./src/probe']": probe}
        self.assertEqual(self.audit_imports(entry, "--host-root", str(host)), expected)
        env = {**os.environ, "OMEGACLAW_HOST_ROOT": str(host)}
        self.assertEqual(self.audit_imports(entry, env=env), expected)
        imports = entry.read_text().splitlines()[:2]
        for index, line in enumerate(imports):
            single = self.root / f"alias-{index}.metta"
            single.write_text(f"{line}\n!(test (hostValue) 7)\n")
            with self.subTest(alias=line):
                self.assert_probe_loads_once(single, host)
        self.assert_probe_loads_once(entry, host)

    # MetaMoHost names hosts/omega for a root holding lib_omega.metta, hosts/core
    # otherwise; only an Omega root goes on the runtime's Python path.
    # Example: <temp>/host plus lib_omega.metta -> .../hosts/omega/loop_hooks.metta
    def test_host_modules_follow_the_host_kind(self):
        host = self.fake_host()
        for hooks in ("dispatch", "loop_hooks"):
            (host / f"src/{hooks}.metta").write_text("")
        entry = self.root / "host-kind.metta"
        entry.write_text("!(import! &self (library MetaMoHost loop_hooks))\n")
        probe = self.root / "host-path.metta"
        probe.write_text('!(import! &self (library Omega src/hostenv.py))\n'
                         '!(println! (py-call (hostenv.on_path)))\n')
        (host / "src/hostenv.py").write_text(
            "import os\nimport sys\n\ndef on_path():\n"
            "    return 'ON-PATH' if os.environ['OMEGACLAW_HOST_ROOT'] in sys.path else 'OFF-PATH'\n")
        for kind, marker in (("core", "OFF-PATH"), ("omega", "ON-PATH")):
            if kind == "omega":
                (host / "lib_omega.metta").write_text("")
            hooks = str((REPO / f"applications/omegaclaw_v1/hosts/{kind}/loop_hooks.metta").resolve())
            with self.subTest(kind=kind):
                self.assertEqual(self.audit_imports(entry, "--host-root", str(host)),
                                 {"[library,'MetaMoHost',loop_hooks]": hooks})
                result = self.launch(probe, "--host-root", str(host))
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(marker, result.stdout)

    # Runs entry against host and checks one probe load and one passing test.
    # Example: self.assert_probe_loads_once(entry, host)
    def assert_probe_loads_once(self, entry, host):
        result = self.launch(entry, "--host-root", str(host))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout.count("HOST-PROBE-LOADED"), 1, result.stdout)
        self.assertEqual(result.stdout.count("✅"), 1, result.stdout)

    # The runtime sees the resolved absolute root: the CLI beats the environment,
    # and a relative environment value is resolved against the caller's directory.
    # Example: OMEGACLAW_HOST_ROOT=host from <temp> -> runtime sees <temp>/host
    def test_runtime_inherits_the_resolved_host_root(self):
        host = self.fake_host()
        entry = self.root / "host-env.metta"
        entry.write_text('!(import! &self (library Omega src/hostenv.py))\n'
                         '!(println! (py-call (hostenv.root)))\n')
        cases = (({"OMEGACLAW_HOST_ROOT": "host"}, ()),
                 ({"OMEGACLAW_HOST_ROOT": str(self.root / "absent")}, ("--host-root", str(host))))
        for overrides, args in cases:
            with self.subTest(env=overrides, args=args):
                result = subprocess.run(
                    [sys.executable, str(LAUNCHER), str(entry), "--workspace", str(WORKSPACE), *args],
                    cwd=self.root, text=True, capture_output=True, timeout=30,
                    env={**os.environ, **overrides},
                )
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(str(host.resolve()), result.stdout)

    # A root without src/loop.metta is refused before anything runs.
    # Example: --host-root <temp> -> exit 2 naming src/loop.metta
    def test_host_root_without_loop_is_rejected(self):
        entry = self.root / "no-host.metta"
        entry.write_text("!(println! \"MUST-NOT-RUN\")\n")
        result = self.launch(entry, "--host-root", str(self.root))
        self.assertEqual(result.returncode, 2)
        self.assertIn("src/loop.metta", result.stderr)
        self.assertNotIn("MUST-NOT-RUN", result.stdout)

    def test_missing_import_is_fatal_before_entry_execution(self):
        entry = self.root / "missing.metta"
        entry.write_text('!(println! "MUST-NOT-RUN")\n!(import! &self "absent")\n')
        result = self.launch(entry)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("import_source", result.stderr)
        self.assertNotIn("MUST-NOT-RUN", result.stdout)

    def test_audit_does_not_execute_application_python(self):
        (self.root / "poison.py").write_text('raise RuntimeError("application Python executed")\n')
        entry = self.root / "audit.metta"
        entry.write_text('!(import! &self "poison.py")\n')
        result = self.launch(entry, "--audit")
        self.assertEqual(result.returncode, 0, result.stderr)
        executed = self.launch(entry)
        self.assertNotEqual(executed.returncode, 0)
        self.assertIn("application Python executed", executed.stderr)

    def test_import_cycle_is_an_error_not_a_partial_module(self):
        entry = self.root / "cycle.metta"
        entry.write_text('!(import! &self "child.metta")\n')
        (self.root / "child.metta").write_text('!(import! &self "cycle.metta")\n')
        result = self.launch(entry)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cyclic_module_import", result.stderr)

    def test_cross_space_module_reimport_rejects_global_recompilation(self):
        (self.root / "value.metta").write_text('(= (globalValue) 42)\n')
        entry = self.root / "spaces.metta"
        entry.write_text('!(import! &self "value.metta")\n'
                         '!(bind! &other (new-space))\n'
                         '!(import! &other "value.metta")\n')
        result = self.launch(entry)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("module_space_conflict", result.stderr)


if __name__ == "__main__":
    unittest.main()
