#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# wmake tools + the whole of src/. Do not "optimise" src/ into a hand-picked
# list before the closure is validated: wmake does not resolve dependencies and
# a missing library is either an undefined symbol or a silently different
# result (plan §2.4: pimpleFoam alone pulls in 61 of 125 libs).
. "$(dirname "$0")/common.sh"

foam_env
log "openfoam-src: wmake tools"
"$FOAM_TREE/wmake/src/Allmake" >>"$LOG" 2>&1 || die "wmake tools failed (see $LOG)"
start=$(date +%s)
log "openfoam-src: building all of src/ (the expensive stage; incremental on rerun)"
( cd "$FOAM_TREE/src" && ./Allwmake -j -s -q ) >>"$LOG" 2>&1 || die "src/ failed (see $LOG)"
log "openfoam-src: done in $(( $(date +%s) - start ))s"
