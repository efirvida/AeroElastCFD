#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# METIS with 64-bit idx_t. No-op when METIS_MODE=system.
. "$(dirname "$0")/common.sh"

[ "$METIS_MODE" = source ] || { log "dep-metis: using system copy"; exit 0; }
dst="$EXT_PREFIX/metis"
[ -f "$dst/lib/libmetis.so" ] && { log "dep-metis: already built"; exit 0; }

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/metis-$METIS_VERSION"
if [ ! -d "$srcdir" ]; then
    curl -fsSL "$METIS_URL" -o "$EXT_PREFIX/src/metis.tar.gz" || die "metis: download failed"
    tar -C "$EXT_PREFIX/src" -xzf "$EXT_PREFIX/src/metis.tar.gz"
fi
log "dep-metis: $METIS_VERSION (IDXTYPEWIDTH=64)"
sed -i 's/^#define IDXTYPEWIDTH .*/#define IDXTYPEWIDTH 64/' "$srcdir/include/metis.h"
grep -q '^#define IDXTYPEWIDTH 64' "$srcdir/include/metis.h" || die "metis: could not set IDXTYPEWIDTH=64"
# metis 5.1.0 predates cmake 4, which rejects its `cmake_minimum_required
# (VERSION 2.8)` (the CMAKE_POLICY_VERSION_MINIMUM env var is not honoured
# through its Makefile). Raise the declared minimum in our extracted copy.
find "$srcdir" -name CMakeLists.txt -exec \
    sed -i -E 's/(cmake_minimum_required *\( *VERSION) *[0-9.]+/\1 3.5/I' {} +
# metis's own Makefile forwards $(MAKEFLAGS) to its inner make as if they were
# targets, so under `make release` the inherited flags ("w") break it
# ("No rule to make target 'w'"). Run it with a clean make environment.
( cd "$srcdir" && env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL make config shared=1 prefix="$dst" \
    && env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL make -j "$WM_NCOMPPROCS" install ) >>"$LOG" 2>&1 || die "metis: build failed (see $LOG)"
