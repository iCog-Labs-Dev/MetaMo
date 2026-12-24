#!/bin/sh
# Build the MetaMo Linux runtime image and run one command in it.
#
# Examples, from MetaMo/applications/omegaclaw_v1:
#   omega_runtime/run.sh                            # runtime checks
#   OMEGA_DIR=~/Omega omega_runtime/run.sh          # checks, including Omega's policy
#   REQUIRE_LANDLOCK=1 OMEGA_DIR=~/Omega omega_runtime/run.sh   # Landlock must enforce
#   omega_runtime/run.sh sh -c 'cd MetaMo && python3 scripts/run-tests.py --root applications/omegaclaw_v1 --exclude repos'
#
# The workspace root (PeTTa with MetaMo and repos/) is mounted at /workspace, the
# container's working directory. OMEGA_DIR, when set, mounts that Omega checkout
# read-only at /omega. Commands run as the calling user, so files written to the
# workspace keep their owner and permission checks behave as they do outside.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
workspace=$(CDPATH= cd -- "$here/../../../.." && pwd)
image=${METAMO_RUNTIME_IMAGE:-metamo-omega-runtime}

docker build --quiet --tag "$image" "$here" >/dev/null

set -- --rm --user "$(id -u):$(id -g)" --env HOME=/tmp \
    --env "REQUIRE_LANDLOCK=${REQUIRE_LANDLOCK:-0}" \
    --volume "$workspace:/workspace" "$image" "$@"
if [ -n "${OMEGA_DIR:-}" ]; then
    omega=$(CDPATH= cd -- "$OMEGA_DIR" && pwd)
    set -- --volume "$omega:/omega:ro" --env OMEGA_DIR=/omega "$@"
fi
exec docker run "$@"
