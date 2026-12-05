#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Toolchain, MPI, plugins repo, free space, ABI collision. No side effects
# except creating the work directory.
. "$(dirname "$0")/common.sh"

# MPI is not here on purpose: configure.sh decides between a system Open MPI and
# building one (dep-openmpi.sh). Only the toolchain is required from the system.
for t in git g++ flex bison cmake make curl tar xz pkg-config; do need "$t"; done

# v2606 is C++14 (gcc >= 7.5). Very new compilers are untested against this tag.
gccmajor=$(g++ -dumpversion | cut -d. -f1)
[ "$gccmajor" -ge 8 ] || die "g++ $gccmajor is too old for $FOAM_TAG (need >= 7.5)"
# Local sibling checkout, not a clone: ../openfoam-fsi-plugins is the default.
[ -d "$PLUGINS_DIR" ] || die "plugins repository not found: $PLUGINS_DIR (expected next to this repo; set PLUGINS_DIR)"

# An OpenFOAM environment pointing somewhere else silently mixes ABIs.
if [ -n "${WM_PROJECT_DIR:-}" ] && [ "$WM_PROJECT_DIR" != "$FOAM_TREE" ]; then
    die "WM_PROJECT_DIR=$WM_PROJECT_DIR but FOAM_TREE=$FOAM_TREE (unset the module first)"
fi

mkdir -p "$BUILD_ROOT"
avail=$(df -Pk "$BUILD_ROOT" | awk 'NR==2 {print $4}')
[ "$avail" -ge 10000000 ] || die "need >= 10 GB free in $BUILD_ROOT, have $((avail / 1024)) MB"
log "check: ok (g++ $gccmajor, free $((avail / 1024)) MB, $WM_NCOMPPROCS jobs)"
