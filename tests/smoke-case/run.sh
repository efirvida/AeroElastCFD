#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke test that really exercises MPI: a 8x8x8 cube, decomposed with scotch,
# then checkMesh on 2 ranks (MPI init/finalize, Pstream, scotch). `-help` is not
# enough: it exits before MPI_Init, which Open MPI 5 reports as an abnormal
# termination. Needs the OpenFOAM env already sourced and mpirun on PATH.
#   bash tests/smoke-case/run.sh
set -euo pipefail
work=$(mktemp -d)
cp -r "$(dirname "$0")/system" "$work/"
cd "$work"
blockMesh >log.blockMesh 2>&1 || { tail -20 log.blockMesh; exit 1; }
decomposePar -force >log.decomposePar 2>&1 || { tail -20 log.decomposePar; exit 1; }
echo "ok decomposePar (scotch)"
mpirun --oversubscribe -np 2 checkMesh -parallel >log.checkMesh 2>&1 \
    || { tail -30 log.checkMesh; exit 1; }
grep -q "Mesh OK" log.checkMesh || { tail -30 log.checkMesh; exit 1; }
echo "ok parallel (checkMesh on 2 ranks)"
