#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SLEPc from source, against the PETSc chosen by configure (source-built or
# system). SLEPc only builds against the same PETSc major.minor, so the pair is
# checked before anything is compiled. Needed by the structural solvers; built
# here so the base image already carries it. No-op when configure found a
# system copy.
. "$(dirname "$0")/common.sh"

# major.minor of a version string
mm() { printf '%s\n' "$1" | cut -d. -f1-2; }

petsc_v=$(pkg-config --modversion PETSc 2>/dev/null) \
    || die "slepc: PETSc.pc not visible (run make deps: dep-petsc comes first)"
[ "$(mm "$petsc_v")" = "$(mm "$SLEPC_VERSION")" ] \
    || die "slepc: versions.conf pins SLEPc $SLEPC_VERSION but PETSc is $petsc_v (major.minor must match)"

if [ "$SLEPC_MODE" != source ]; then
    v=$(pkg-config --modversion slepc 2>/dev/null) \
        || die "slepc: SLEPC_MODE=system but slepc.pc is not visible (run make configure)"
    [ "$(mm "$v")" = "$(mm "$petsc_v")" ] \
        || die "slepc: system SLEPc $v does not match PETSc $petsc_v"
    log "dep-slepc: using system copy ($v)"
    exit 0
fi

dst="$SLEPC_PREFIX"
if [ -f "$dst/lib/libslepc.so" ] \
    && [ "$(PKG_CONFIG_PATH="$dst/lib/pkgconfig:${PKG_CONFIG_PATH:-}" pkg-config --modversion slepc 2>/dev/null)" = "$SLEPC_VERSION" ]; then
    log "dep-slepc: already built ($SLEPC_VERSION)"
    exit 0
fi

need git
need make
need mpicc

petsc_dir=$(pkg-config --variable=prefix PETSc)
[ -f "$petsc_dir/include/petscconf.h" ] || die "slepc: no PETSc installation at $petsc_dir"

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/slepc-$SLEPC_VERSION"
if [ ! -d "$srcdir/.git" ]; then
    rm -rf "$srcdir"
    git clone --depth 1 --branch "v$SLEPC_VERSION" "$SLEPC_URL" "$srcdir" \
        >>"$LOG" 2>&1 || die "slepc: clone of v$SLEPC_VERSION failed (see $LOG)"
fi

rm -rf "$dst"
log "dep-slepc: $SLEPC_VERSION against PETSc $petsc_v ($petsc_dir)"
# A prefix-installed PETSc has no PETSC_ARCH; SLEPc builds in its own
# installed-* arch dir and installs to --prefix.
( cd "$srcdir" && \
    export SLEPC_DIR="$srcdir" PETSC_DIR="$petsc_dir" && unset PETSC_ARCH && \
    ./configure --prefix="$dst" && \
    make MAKE_NP="$WM_NCOMPPROCS" && \
    make install ) >>"$LOG" 2>&1 \
    || die "slepc: build failed (see $LOG)"

[ -f "$dst/lib/libslepc.so" ] || die "slepc: libslepc.so not installed in $dst/lib"
got=$(PKG_CONFIG_PATH="$dst/lib/pkgconfig:${PKG_CONFIG_PATH:-}" pkg-config --modversion slepc 2>/dev/null) \
    || die "slepc: slepc.pc not installed in $dst/lib/pkgconfig"
[ "$got" = "$SLEPC_VERSION" ] \
    || die "slepc: installed $got but versions.conf pins $SLEPC_VERSION"
log "dep-slepc: $SLEPC_VERSION installed in $dst"
