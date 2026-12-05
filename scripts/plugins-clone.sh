#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Clone the plugins repository (PLUGINS_URL at PLUGINS_REF, shallow). An
# existing checkout at PLUGINS_DIR is used as is, so a developer can point
# PLUGINS_DIR at a working copy without it being touched.
. "$(dirname "$0")/common.sh"

if [ -d "$PLUGINS_DIR/.git" ]; then
    log "plugins-clone: using existing $PLUGINS_DIR @ $(git -C "$PLUGINS_DIR" rev-parse --short HEAD)"
    exit 0
fi
[ ! -e "$PLUGINS_DIR" ] || die "plugins-clone: $PLUGINS_DIR exists and is not a git checkout"
mkdir -p "$(dirname "$PLUGINS_DIR")"
git clone --depth 1 --branch "$PLUGINS_REF" "$PLUGINS_URL" "$PLUGINS_DIR" >>"$LOG" 2>&1 \
    || die "plugins-clone: clone of $PLUGINS_URL@$PLUGINS_REF failed (see $LOG)"
log "plugins-clone: $PLUGINS_URL@$PLUGINS_REF -> $(git -C "$PLUGINS_DIR" rev-parse --short HEAD)"
