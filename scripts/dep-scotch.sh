#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SCOTCH + PT-SCOTCH with 64-bit integers. No-op when SCOTCH_MODE=system.
. "$(dirname "$0")/common.sh"

[ "$SCOTCH_MODE" = source ] || { log "dep-scotch: using system copy"; exit 0; }
dst="$EXT_PREFIX/scotch"
[ -f "$dst/lib/libptscotch.so" ] && { log "dep-scotch: already built"; exit 0; }

srcdir="$EXT_PREFIX/src/scotch"
mkdir -p "$EXT_PREFIX/src"
[ -d "$srcdir/.git" ] || git clone --depth 1 --branch "$SCOTCH_REF" "$SCOTCH_URL" "$srcdir" \
    >>"$LOG" 2>&1 || die "scotch: clone failed (see $LOG)"
log "dep-scotch: $SCOTCH_REF (INTSIZE=64, with ptscotch)"
cmake -S "$srcdir" -B "$srcdir/build" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$dst" -DCMAKE_INSTALL_LIBDIR=lib \
    -DBUILD_SHARED_LIBS=ON -DINTSIZE=64 -DBUILD_PTSCOTCH=ON \
    -DBUILD_LIBESMUMPS=OFF -DBUILD_LIBSCOTCHMETIS=OFF -DBUILD_FORTRAN=OFF \
    >>"$LOG" 2>&1 || die "scotch: cmake failed (see $LOG)"
cmake --build "$srcdir/build" -j "$WM_NCOMPPROCS" >>"$LOG" 2>&1 || die "scotch: build failed (see $LOG)"
cmake --install "$srcdir/build" >>"$LOG" 2>&1 || die "scotch: install failed"
grep -Eq 'typedef +(int64_t|long) +SCOTCH_Num' "$dst/include/scotch.h" \
    || die "scotch: SCOTCH_Num is not 64-bit in $dst/include/scotch.h"
