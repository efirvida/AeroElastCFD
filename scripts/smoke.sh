#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Proof of portability: unpack a release tarball into a bare container at an
# arbitrary path and run it. Nothing from the build host is available.
# The tarball is unpacked here and the tree mounted read-only: bare ubuntu and
# debian images have no xz, and installing it would make them less bare.
#   scripts/smoke.sh <tarball.tar.xz> [image ...]   (default: ubuntu:22.04 debian:12)
set -u
tarball=$(readlink -f "${1:?usage: smoke.sh <tarball.tar.xz> [image ...]}")
shift
images=("$@"); [ ${#images[@]} -gt 0 ] || images=(ubuntu:22.04 debian:12)
rt="${CONTAINER_RT:-docker}"
case="$(cd "$(dirname "$0")/../tests/smoke-case" && pwd)"
tree=$(mktemp -d); trap 'rm -rf "$tree"' EXIT
tar -C "$tree" -xJf "$tarball" || { echo "smoke.sh: cannot unpack $tarball" >&2; exit 1; }
fail=0
for img in "${images[@]}"; do
    echo "== $img"
    out=$("$rt" run --rm -v "$tree":/srv/elsewhere:ro -v "$case":/case:ro "$img" bash -c '
        set -e
        cd /srv/elsewhere
        . ./*/opt/aeroelast-cfd/env.sh
        echo "WM_PROJECT_DIR=$WM_PROJECT_DIR"
        for a in simpleFoam pimpleFoam blockMesh decomposePar; do "$a" -help >/dev/null; echo "ok $a"; done
        # Plain commands, not `cmd && echo`: a failure must stop the test.
        if command -v precice-tools >/dev/null; then
            v=$(precice-tools version 2>/dev/null)
            echo "ok precice-tools ($(printf "%s\n" "$v" | tail -1 | cut -d";" -f1))"
        fi
        if [ -d "$WM_PROJECT_DIR/ext/openmpi" ]; then
            export OMPI_ALLOW_RUN_AS_ROOT=1 OMPI_ALLOW_RUN_AS_ROOT_CONFIRM=1
            mpirun --oversubscribe -np 2 hostname >/dev/null
            echo "ok mpirun"
            bash /case/run.sh
        else
            echo "no bundled MPI: skipping mpirun"
        fi
    ' 2>&1)
    rc=$?
    printf '%s\n' "$out" | sed 's/^/   /'
    [ "$rc" -eq 0 ] || { echo "   FAIL $img"; fail=1; }
done
exit $fail
