#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Remove OpenFOAM build products (not the sources, deps or stamps' directory).
. "$(dirname "$0")/common.sh"

[ -f "$FOAM_TREE/Allwclean" ] || die "nothing to clean at $FOAM_TREE"
foam_env
( cd "$FOAM_TREE" && ./Allwclean ) >>"$LOG" 2>&1
log "clean: $FOAM_TREE"
