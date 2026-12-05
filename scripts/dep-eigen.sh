#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Eigen3 from source (header-only, but preCICE needs its CMake package). No-op
# when configure found a usable system copy.
. "$(dirname "$0")/common.sh"

if [ "$EIGEN_MODE" != source ]; then
    log "dep-eigen: using system copy"
    exit 0
fi

dst="$EIGEN_PREFIX"
cfg="$dst/share/eigen3/cmake/Eigen3Config.cmake"
if [ -f "$cfg" ]; then
    log "dep-eigen: already built ($EIGEN_VERSION)"
    exit 0
fi

need curl
need tar
need cmake

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/eigen-$EIGEN_VERSION"
if [ ! -d "$srcdir" ]; then
    curl -fsSL "$EIGEN_URL" -o "$EXT_PREFIX/src/eigen.tar.gz" || die "eigen: download failed"
    tar -C "$EXT_PREFIX/src" -xzf "$EXT_PREFIX/src/eigen.tar.gz"
fi

log "dep-eigen: $EIGEN_VERSION"
rm -rf "$dst" "$srcdir/build"
cmake -S "$srcdir" -B "$srcdir/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$dst" \
    -DBUILD_TESTING=OFF \
    -DEIGEN_BUILD_DOC=OFF \
    >>"$LOG" 2>&1 || die "eigen: cmake failed (see $LOG)"
cmake --build "$srcdir/build" -j "$WM_NCOMPPROCS" >>"$LOG" 2>&1 \
    || die "eigen: build failed (see $LOG)"
cmake --install "$srcdir/build" >>"$LOG" 2>&1 || die "eigen: install failed (see $LOG)"

[ -f "$cfg" ] || die "eigen: CMake config not installed at $cfg"
log "dep-eigen: $EIGEN_VERSION installed in $dst"
