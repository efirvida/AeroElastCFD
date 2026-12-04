#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Acceptance checks that need no case: expected libraries exist, the five
# plugins are built and have no undefined symbols (plan §5: A1, A2).
. "$(dirname "$0")/common.sh"

foam_env
libdir="$FOAM_TREE/platforms/$WM_OPTIONS/lib"
missing=""
for lib in $(list libs.list); do
    [ -f "$libdir/$lib.so" ] || missing="$missing $lib"
done
[ -f "$libdir/libOSspecific.o" ] || missing="$missing libOSspecific.o"
[ -f "$libdir/sys-openmpi/libPstream.so" ] || missing="$missing sys-openmpi/libPstream.so"
[ -z "$missing" ] || die "libraries not produced:$missing"
log "verify: all expected libraries present"

bad=""
for so in libsolidBodyDisplacementLaplacianZoneFvMotionSolver.so \
          libdynamicOversetZoneDisplacementFvMesh.so libfsiOmega.so \
          libpreciceAdapterFunctionObject.so libturbinesFoam.so
do
    f="$FOAM_USER_LIBBIN/$so"
    [ -f "$f" ] || { bad="$bad $so(absent)"; continue; }
    if ldd -r "$f" 2>&1 | grep -q "undefined symbol"; then bad="$bad $so(undefined)"; fi
done
[ -z "$bad" ] || die "plugin link check failed:$bad"
log "verify: 5 plugin libraries built, no undefined symbols"
