#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# FFTW3 (double). No-op when FFTW_MODE=system.
. "$(dirname "$0")/common.sh"

[ "$FFTW_MODE" = source ] || { log "dep-fftw: using system copy"; exit 0; }
dst="$EXT_PREFIX/fftw"
[ -f "$dst/lib64/libfftw3.so" ] && { log "dep-fftw: already built"; exit 0; }

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/fftw-$FFTW_VERSION"
if [ ! -d "$srcdir" ]; then
    curl -fsSL "$FFTW_URL" -o "$EXT_PREFIX/src/fftw.tar.gz" || die "fftw: download failed"
    tar -C "$EXT_PREFIX/src" -xzf "$EXT_PREFIX/src/fftw.tar.gz"
fi
log "dep-fftw: $FFTW_VERSION"
( cd "$srcdir" && ./configure --prefix="$dst" --libdir="$dst/lib64" \
    --enable-shared --disable-static --enable-threads \
    && make -j "$WM_NCOMPPROCS" && make install ) >>"$LOG" 2>&1 || die "fftw: build failed (see $LOG)"
