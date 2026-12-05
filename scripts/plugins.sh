#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the plugins repository against this tree, into the private prefix.
. "$(dirname "$0")/common.sh"

foam_env
pkg-config --exists libprecice \
    || die "precice: libprecice.pc not found; build it first with 'make deps'"
log "plugins: building $PLUGINS_DIR into $FOAM_USER_LIBBIN"
( cd "$PLUGINS_DIR" && ./Allwmake ) >>"$LOG" 2>&1 || die "plugin build failed (see $LOG)"
