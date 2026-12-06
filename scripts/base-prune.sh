#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Shrink a finished `make base` for the base image: drop what only an
# incremental rebuild of OpenFOAM or a dependency would need (object files,
# unpacked sources, tarballs). Kept: the installed dep prefixes, the OpenFOAM
# tree (etc/, bin/, src/ headers and lnInclude, platforms/ libs and apps,
# .git for the commit id), build.conf and the stamps, so `make package` on top
# only runs plugins-clone, plugins, verify and package.
. "$(dirname "$0")/common.sh"

[ -f "$BUILD_ROOT/stamps/openfoam-apps" ] || die "base-prune: run 'make base' first"
log "base-prune: before $(du -sh "$BUILD_ROOT" | cut -f1)"
rm -rf "$FOAM_TREE/build" "$EXT_PREFIX/src" "$DIST"
log "base-prune: after  $(du -sh "$BUILD_ROOT" | cut -f1)"
# The build log of the image is kept apart; releases start a fresh one.
mv "$LOG" "$BUILD_ROOT/base-build.log"
