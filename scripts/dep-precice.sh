#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# preCICE from source. The OpenFOAM adapter plugin links against libprecice, so
# it must exist before plugins.sh. No-op when configure found a system copy.
. "$(dirname "$0")/common.sh"

if [ "$PRECICE_MODE" != source ]; then
    pkg-config --exists libprecice \
        || die "precice: PRECICE_MODE=system but libprecice.pc is not visible (run make configure)"
    log "dep-precice: using system copy ($(pkg-config --modversion libprecice))"
    exit 0
fi

dst="$PRECICE_PREFIX"
pc="$dst/lib/pkgconfig/libprecice.pc"
if [ -f "$pc" ] && [ "$(PKG_CONFIG_PATH="$dst/lib/pkgconfig" pkg-config --modversion libprecice 2>/dev/null)" = "$PRECICE_VERSION" ]; then
    log "dep-precice: already built ($PRECICE_VERSION)"
    exit 0
fi

need cmake
need git
need mpicc
need pkg-config

# Mandatory dependencies that preCICE does not vendor. Boost is checked by
# CMake itself (it needs the Boost CMake config, not only the headers). These
# resolve to the source-built prefix or to a system copy, depending on
# configure's decision.
pkg-config --exists libxml-2.0 \
    || die "precice: libxml2 not visible; run 'make deps' or install libxml2-devel"
pkg-config --exists eigen3 \
    || die "precice: Eigen3 not visible; run 'make deps' or install eigen3-devel (need >= 3.4)"

petsc=ON
[ "${PRECICE_PETSC:-ON}" = OFF ] && petsc=OFF
if [ "$petsc" = ON ]; then
    pkg-config --exists PETSc \
        || die "precice: PETSc.pc not found; build it first with 'make deps' (or set PRECICE_PETSC=OFF)"
fi

mkdir -p "$EXT_PREFIX/src"
srcdir="$EXT_PREFIX/src/precice-$PRECICE_VERSION"
if [ ! -d "$srcdir/.git" ]; then
    rm -rf "$srcdir"
    git clone --depth 1 --branch "v$PRECICE_VERSION" "$PRECICE_URL" "$srcdir" \
        >>"$LOG" 2>&1 || die "precice: clone of v$PRECICE_VERSION failed (see $LOG)"
fi

# Rebuild from scratch when switching versions or options: preCICE's CMake
# install is not relocatable and a stale prefix would mix headers and .so.
rm -rf "$dst" "$srcdir/build"
log "dep-precice: $PRECICE_VERSION (PETSc=$petsc)"
cmake_args=(
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_INSTALL_PREFIX="$dst"
    -DCMAKE_INSTALL_LIBDIR=lib
    -DPRECICE_FEATURE_MPI_COMMUNICATION=ON
    -DPRECICE_FEATURE_PETSC_MAPPING="$petsc"
    -DPRECICE_FEATURE_PYTHON_ACTIONS=OFF
    -DPRECICE_BINDINGS_FORTRAN=OFF
    -DPRECICE_BUILD_TOOLS=ON
    -DBUILD_TESTING=OFF
    -DPRECICE_CONFIGURE_PACKAGE_GENERATION=OFF
)
# Eigen installs its config under share/eigen3/cmake, which CMake does not
# always find through CMAKE_PREFIX_PATH on case-sensitive filesystems.
[ "$EIGEN_MODE" != source ] || cmake_args+=("-DEigen3_DIR=$EIGEN_PREFIX/share/eigen3/cmake")
cmake -S "$srcdir" -B "$srcdir/build" "${cmake_args[@]}" >>"$LOG" 2>&1 \
    || die "precice: cmake failed (see $LOG; check Boost >= 1.83, Eigen >= 3.4 and libxml2)"
cmake --build "$srcdir/build" -j "$WM_NCOMPPROCS" >>"$LOG" 2>&1 \
    || die "precice: build failed (see $LOG)"
cmake --install "$srcdir/build" >>"$LOG" 2>&1 \
    || die "precice: install failed (see $LOG)"

[ -f "$dst/lib/libprecice.so" ] || die "precice: libprecice.so not installed in $dst/lib"
got=$(PKG_CONFIG_PATH="$dst/lib/pkgconfig" pkg-config --modversion libprecice 2>/dev/null) \
    || die "precice: libprecice.pc not installed in $dst/lib/pkgconfig"
[ "$got" = "$PRECICE_VERSION" ] \
    || die "precice: installed $got but versions.conf pins $PRECICE_VERSION"
log "dep-precice: $PRECICE_VERSION installed in $dst"
