#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Boost from source (the components preCICE needs). No-op when configure found
# a usable system copy with its CMake config.
. "$(dirname "$0")/common.sh"

if [ "$BOOST_MODE" != source ]; then
    log "dep-boost: using system copy"
    exit 0
fi

dst="$BOOST_PREFIX"
cfg="$dst/lib/cmake/Boost-$BOOST_VERSION/BoostConfig.cmake"
if [ -f "$cfg" ]; then
    log "dep-boost: already built ($BOOST_VERSION)"
    exit 0
fi

need curl
need tar
need g++

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/boost_${BOOST_VERSION//./_}"
if [ ! -d "$srcdir" ]; then
    curl -fsSL "$BOOST_URL" -o "$EXT_PREFIX/src/boost.tar.gz" || die "boost: download failed"
    tar -C "$EXT_PREFIX/src" -xzf "$EXT_PREFIX/src/boost.tar.gz"
fi

# Boost.Log links Boost.Filesystem/DateTime/Regex; list them explicitly so b2
# builds the shared libraries preCICE and its CMake config expect.
libs="log,program_options,thread,filesystem,date_time,regex"
log "dep-boost: $BOOST_VERSION ($libs)"
( cd "$srcdir" && \
    ./bootstrap.sh --prefix="$dst" --with-libraries="$libs" && \
    ./b2 -j "$WM_NCOMPPROCS" --layout=system link=shared runtime-link=shared install ) \
    >>"$LOG" 2>&1 || die "boost: build failed (see $LOG)"

[ -f "$cfg" ] || die "boost: CMake config not installed at $cfg"
log "dep-boost: $BOOST_VERSION installed in $dst"
