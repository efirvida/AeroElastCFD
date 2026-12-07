#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Proof of portability: unpack a release tarball into a bare container at an
# arbitrary path and run it. Nothing from the build host is available.
#   scripts/smoke.sh <tarball.tar.xz> [image ...]   (default: ubuntu:22.04 debian:12)
set -u
tarball=$(readlink -f "${1:?usage: smoke.sh <tarball.tar.xz> [image ...]}")
shift
images=("$@"); [ ${#images[@]} -gt 0 ] || images=(ubuntu:22.04 debian:12)
rt="${CONTAINER_RT:-docker}"
case="$(cd "$(dirname "$0")/../tests/smoke-case" && pwd)"
fail=0
for img in "${images[@]}"; do
    echo "== $img"
    out=$("$rt" run --rm -v "$tarball":/in/pkg.tar.xz:ro -v "$case":/case:ro "$img" bash -c '
        set -e
        mkdir -p /srv/elsewhere && cd /srv/elsewhere
        tar -xJf /in/pkg.tar.xz
        . ./*/opt/aeroelast-cfd/env.sh
        echo "WM_PROJECT_DIR=$WM_PROJECT_DIR"
        for a in simpleFoam pimpleFoam blockMesh decomposePar; do "$a" -help >/dev/null; echo "ok $a"; done
        command -v precice-tools >/dev/null && precice-tools version | head -1
        if [ -d "$WM_PROJECT_DIR/ext/openmpi" ]; then
            export OMPI_ALLOW_RUN_AS_ROOT=1 OMPI_ALLOW_RUN_AS_ROOT_CONFIRM=1
            mpirun --oversubscribe -np 2 hostname >/dev/null && echo "ok mpirun"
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
