#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Open MPI from source. No-op when configure found a usable system one.
. "$(dirname "$0")/common.sh"

[ "$MPI_MODE" = source ] || { log "dep-openmpi: using system copy ($MPI_BIN)"; exit 0; }
dst="$EXT_PREFIX/openmpi"
[ -x "$dst/bin/mpicc" ] && { log "dep-openmpi: already built"; exit 0; }

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/openmpi-$OPENMPI_VERSION"
if [ ! -d "$srcdir" ]; then
    curl -fsSL "$OPENMPI_URL" -o "$EXT_PREFIX/src/openmpi.tar.bz2" || die "openmpi: download failed"
    tar -C "$EXT_PREFIX/src" -xjf "$EXT_PREFIX/src/openmpi.tar.bz2"
fi
log "dep-openmpi: $OPENMPI_VERSION (this takes a while)"
( cd "$srcdir" && ./configure --prefix="$dst" --enable-shared --disable-static \
    --disable-mpi-fortran --without-verbs \
    && make -j "$WM_NCOMPPROCS" && make install ) >>"$LOG" 2>&1 \
    || die "openmpi: build failed (see $LOG)"
"$dst/bin/mpicc" --showme:version >>"$LOG" 2>&1 || die "openmpi: mpicc does not run"
