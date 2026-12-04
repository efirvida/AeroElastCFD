#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Clone the pinned OpenFOAM tag (shallow).
. "$(dirname "$0")/common.sh"

if [ -d "$FOAM_TREE/.git" ]; then
    log "openfoam-clone: $FOAM_TREE already present"
    exit 0
fi
mkdir -p "$BUILD_ROOT"
git clone --depth 1 --branch "$FOAM_TAG" "$FOAM_URL" "$FOAM_TREE" >>"$LOG" 2>&1 \
    || die "clone of $FOAM_TAG failed (see $LOG)"
git -C "$FOAM_TREE" rev-parse HEAD > "$FOAM_TREE/.build-commit"
log "openfoam-clone: $FOAM_TAG @ $(git -C "$FOAM_TREE" rev-parse --short HEAD)"
