#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copy the staged distribution to PREFIX (default /opt/aeroelast-cfd). The build
# stays under BUILD_ROOT; this is the only step that touches anything outside.
. "$(dirname "$0")/common.sh"

PREFIX="${PREFIX:-/opt/aeroelast-cfd}"
staged=$(find "$DIST" -maxdepth 3 -type d -path '*/opt/aeroelast-cfd' | head -1)
[ -n "$staged" ] || die "nothing staged in $DIST (run: make package)"
mkdir -p "$PREFIX" 2>/dev/null || die "cannot create $PREFIX (create it first or set PREFIX)"
cp -a "$staged/." "$PREFIX/"
log "install: $staged -> $PREFIX"
