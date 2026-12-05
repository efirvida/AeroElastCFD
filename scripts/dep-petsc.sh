#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# PETSc from source. preCICE uses it for the global-iterative RBF mappings (and
# finds it through pkg-config). No-op when configure found a system copy.
. "$(dirname "$0")/common.sh"

if [ "$PETSC_MODE" != source ]; then
    pkg-config --exists PETSc \
        || die "petsc: PETSC_MODE=system but PETSc.pc is not visible (run make configure)"
    log "dep-petsc: using system copy ($(pkg-config --modversion PETSc))"
    exit 0
fi

dst="$PETSC_PREFIX"
pc="$dst/lib/pkgconfig/PETSc.pc"
# preCICE compiles C++ against the PETSc headers, so PETSC_HAVE_CXX must be on.
if [ -f "$pc" ] \
    && [ "$(PKG_CONFIG_PATH="$dst/lib/pkgconfig" pkg-config --modversion PETSc 2>/dev/null)" = "$PETSC_VERSION" ] \
    && grep -q '^#define PETSC_HAVE_CXX 1' "$dst/include/petscconf.h" 2>/dev/null; then
    log "dep-petsc: already built ($PETSC_VERSION)"
    exit 0
fi

need git
need make
need mpicc

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/petsc-$PETSC_VERSION"
if [ ! -d "$srcdir/.git" ]; then
    rm -rf "$srcdir"
    git clone --depth 1 --branch "v$PETSC_VERSION" "$PETSC_URL" "$srcdir" \
        >>"$LOG" 2>&1 || die "petsc: clone of v$PETSC_VERSION failed (see $LOG)"
fi

arch=arch-linux-c-opt
rm -rf "$dst" "$srcdir/$arch" "$srcdir/configure.log"
unset PETSC_DIR
log "dep-petsc: $PETSC_VERSION (shared, C/C++; BLAS/LAPACK via f2c)"
( cd "$srcdir" && \
    PETSC_ARCH="$arch" ./configure \
        --prefix="$dst" \
        --with-shared-libraries=1 \
        --with-debugging=0 \
        --with-cc=mpicc \
        --with-cxx=mpicxx \
        --with-fc=0 \
        --with-fortran-bindings=0 \
        --download-f2cblaslapack=1 \
        --with-x=0 \
        --with-hdf5=0 \
        --with-yaml=0 && \
    make PETSC_DIR="$srcdir" PETSC_ARCH="$arch" -j "$WM_NCOMPPROCS" all && \
    make PETSC_DIR="$srcdir" PETSC_ARCH="$arch" install ) >>"$LOG" 2>&1 \
    || die "petsc: build failed (see $LOG)"

[ -f "$dst/lib/libpetsc.so" ] || die "petsc: libpetsc.so not installed in $dst/lib"
got=$(PKG_CONFIG_PATH="$dst/lib/pkgconfig" pkg-config --modversion PETSc 2>/dev/null) \
    || die "petsc: PETSc.pc not installed in $dst/lib/pkgconfig"
[ "$got" = "$PETSC_VERSION" ] \
    || die "petsc: installed $got but versions.conf pins $PETSC_VERSION"
log "dep-petsc: $PETSC_VERSION installed in $dst"
