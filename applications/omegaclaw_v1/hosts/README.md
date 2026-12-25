# Host-specific modules

MetaMo imports these as `(library MetaMoHost <name>)`. The launcher resolves the
package to `hosts/omega` when the host root contains `lib_omega.metta`, and to
`hosts/core` otherwise. Both directories provide the same module names.

| Module | Purpose |
|---|---|
| `loop_hooks` | The host's loop-hook API (`configureCoreLoop*`, `coreLoop*`). |
| `test_host_set` | Host modules the offline tests share, in the host's order, without memory. |
| `test_host_checks` | Offline checks for the host-specific fixtures. |
| `test_frame_skills` | The frame skill list offline tests expect on that host. |
