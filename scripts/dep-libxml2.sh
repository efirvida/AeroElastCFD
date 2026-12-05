#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# libxml2 from source. No-op when configure found a usable system copy.
. "$(dirname "$0")/common.sh"

if [ "$LIBXML2_MODE" != source ]; then
    log "dep-libxml2: using system copy"
    exit 0
fi

dst="$LIBXML2_PREFIX"
pc="$dst/lib/pkgconfig/libxml-2.0.pc"
if [ -f "$pc" ]; then
    log "dep-libxml2: already built ($LIBXML2_VERSION)"
    exit 0
fi

need curl
need tar
need cmake

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/libxml2-$LIBXML2_VERSION"
if [ ! -d "$srcdir" ]; then
    curl -fsSL "$LIBXML2_URL" -o "$EXT_PREFIX/src/libxml2.tar.xz" || die "libxml2: download failed"
    tar -C "$EXT_PREFIX/src" -xJf "$EXT_PREFIX/src/libxml2.tar.xz"
fi

log "dep-libxml2: $LIBXML2_VERSION (no Python, zlib, lzma, iconv or HTTP)"
rm -rf "$dst" "$srcdir/build"
cmake -S "$srcdir" -B "$srcdir/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$dst" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DBUILD_SHARED_LIBS=ON \
    -DLIBXML2_WITH_PYTHON=OFF \
    -DLIBXML2_WITH_ZLIB=OFF \
    -DLIBXML2_WITH_LZMA=OFF \
    -DLIBXML2_WITH_ICONV=OFF \
    -DLIBXML2_WITH_HTTP=OFF \
    -DLIBXML2_WITH_MODULES=OFF \
    -DLIBXML2_WITH_PROGRAMS=OFF \
    -DLIBXML2_WITH_TESTS=OFF \
    >>"$LOG" 2>&1 || die "libxml2: cmake failed (see $LOG)"
cmake --build "$srcdir/build" -j "$WM_NCOMPPROCS" >>"$LOG" 2>&1 \
    || die "libxml2: build failed (see $LOG)"
cmake --install "$srcdir/build" >>"$LOG" 2>&1 || die "libxml2: install failed (see $LOG)"

[ -f "$pc" ] || die "libxml2: pkg-config file not installed at $pc"
log "dep-libxml2: $LIBXML2_VERSION installed in $dst"
