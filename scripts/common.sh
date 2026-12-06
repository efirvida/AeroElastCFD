# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Shared by every scripts/*.sh: paths, versions, log, die, foam_env.
# Source it; do not execute it. The scripts are bash because OpenFOAM's own
# etc/bashrc is bash-only.
#
# Variables (environment wins over versions.conf and the defaults below):
#   BUILD_ROOT     everything the build creates (default $REPO_DIR/build, git-ignored)
#     FOAM_TREE      OpenFOAM checkout        (default $BUILD_ROOT/openfoam)
#                    (not FOAM_SRC: etc/bashrc overwrites that name)
#     EXT_PREFIX     deps built from source   (default $BUILD_ROOT/ext)
#     PLUGINS_BUILD  where the plugins install (default $BUILD_ROOT/plugins)
#     PETSC_PREFIX   PETSc built from source    (default $EXT_PREFIX/petsc)
#     PRECICE_PREFIX preCICE built from source (default $EXT_PREFIX/precice)
#     DIST           release output           (default $BUILD_ROOT/dist)
#     LOG            build log                (default $BUILD_ROOT/build.log)
#   PLUGINS_DIR    plugins checkout           (default $BUILD_ROOT/openfoam-fsi-plugins,
#                  cloned from PLUGINS_URL@PLUGINS_REF; an existing checkout is used as is)
#   FOAM_LABEL_SIZE 32|64                     (default 64)
#   WM_NCOMPPROCS  parallel jobs              (default nproc)

set -euo pipefail

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPTS_DIR/.." && pwd)"

# versions.conf: KEY=VALUE lines; keep a value already set in the environment.
while IFS='=' read -r _k _v; do
    case "$_k" in ''|'#'*) continue ;; esac
    [ -n "${!_k:-}" ] || export "$_k=$_v"
done < "$REPO_DIR/versions.conf"
unset _k _v

FOAM_LABEL_SIZE="${FOAM_LABEL_SIZE:-64}"
BUILD_ROOT="${BUILD_ROOT:-$REPO_DIR/build}"
FOAM_TREE="${FOAM_TREE:-$BUILD_ROOT/openfoam}"
EXT_PREFIX="${EXT_PREFIX:-$BUILD_ROOT/ext}"
PLUGINS_DIR="${PLUGINS_DIR:-$BUILD_ROOT/openfoam-fsi-plugins}"
PLUGINS_BUILD="${PLUGINS_BUILD:-$BUILD_ROOT/plugins}"
BOOST_PREFIX="${BOOST_PREFIX:-$EXT_PREFIX/boost}"
EIGEN_PREFIX="${EIGEN_PREFIX:-$EXT_PREFIX/eigen}"
LIBXML2_PREFIX="${LIBXML2_PREFIX:-$EXT_PREFIX/libxml2}"
PETSC_PREFIX="${PETSC_PREFIX:-$EXT_PREFIX/petsc}"
SLEPC_PREFIX="${SLEPC_PREFIX:-$EXT_PREFIX/slepc}"
PRECICE_PREFIX="${PRECICE_PREFIX:-$EXT_PREFIX/precice}"
DIST="${DIST:-$BUILD_ROOT/dist}"
WM_NCOMPPROCS="${WM_NCOMPPROCS:-$(nproc)}"
EXTRA_APPS="${EXTRA_APPS:-}"
LOG="${LOG:-$BUILD_ROOT/build.log}"
mkdir -p "$BUILD_ROOT"
CONF="${BUILD_CONF:-$BUILD_ROOT/build.conf}"

# Per-dependency decision written by configure.sh: system | source. Default
# when nothing is configured: from source, so a bare machine still works.
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
# MPI: system (an Open MPI >= 4 found by configure, MPI_BIN = its bin dir; empty
# means "already on PATH") or source (built by dep-openmpi.sh). Its bin dir goes
# first on PATH for every script, because ptscotch and OpenFOAM's Pstream both
# compile against whatever `mpicc` resolves to.
MPI_MODE="${WITH_MPI:-${MPI_MODE:-source}}"
MPI_BIN="${MPI_BIN:-}"
[ "$MPI_MODE" != source ] || MPI_BIN="$EXT_PREFIX/openmpi/bin"
if [ -n "$MPI_BIN" ]; then
    export PATH="$MPI_BIN:$PATH"
    [ ! -d "${MPI_BIN%/bin}/lib" ] || export LD_LIBRARY_PATH="${MPI_BIN%/bin}/lib:${LD_LIBRARY_PATH:-}"
fi
# Conda flavour: wmake ignores CPPFLAGS/LDFLAGS, and conda's gcc does not search
# $CONDA_PREFIX/include on its own, so system libraries living in the environment
# (zlib.h, ...) are invisible to OpenFOAM's build. Expose them explicitly.
if [ "${FLAVOUR:-}" = conda ] && [ -n "${CONDA_PREFIX:-}" ]; then
    export CPATH="$CONDA_PREFIX/include${CPATH:+:$CPATH}"
    export LIBRARY_PATH="$CONDA_PREFIX/lib${LIBRARY_PATH:+:$LIBRARY_PATH}"
fi
SCOTCH_MODE="${WITH_SCOTCH:-${SCOTCH_MODE:-source}}"
METIS_MODE="${WITH_METIS:-${METIS_MODE:-source}}"
FFTW_MODE="${WITH_FFTW:-${FFTW_MODE:-source}}"
BOOST_MODE="${WITH_BOOST:-${BOOST_MODE:-source}}"
EIGEN_MODE="${WITH_EIGEN:-${EIGEN_MODE:-source}}"
LIBXML2_MODE="${WITH_LIBXML2:-${LIBXML2_MODE:-source}}"
PETSC_MODE="${WITH_PETSC:-${PETSC_MODE:-source}}"
SLEPC_MODE="${WITH_SLEPC:-${SLEPC_MODE:-source}}"
PRECICE_MODE="${WITH_PRECICE:-${PRECICE_MODE:-source}}"

# Source-built preCICE dependencies must be visible to CMake (Boost and Eigen
# configs), pkg-config (libxml2 and PETSc) and the dynamic loader.
if [ "$BOOST_MODE" = source ]; then
    export CMAKE_PREFIX_PATH="$BOOST_PREFIX:${CMAKE_PREFIX_PATH:-}"
    export LD_LIBRARY_PATH="$BOOST_PREFIX/lib:${LD_LIBRARY_PATH:-}"
    export Boost_ROOT="$BOOST_PREFIX"
fi
if [ "$EIGEN_MODE" = source ]; then
    export CMAKE_PREFIX_PATH="$EIGEN_PREFIX:${CMAKE_PREFIX_PATH:-}"
    export Eigen3_ROOT="$EIGEN_PREFIX"
fi
[ "$LIBXML2_MODE" != source ] \
    || export CMAKE_PREFIX_PATH="$LIBXML2_PREFIX:${CMAKE_PREFIX_PATH:-}"
if [ "$LIBXML2_MODE" = source ]; then
    export PKG_CONFIG_PATH="$LIBXML2_PREFIX/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
    export LD_LIBRARY_PATH="$LIBXML2_PREFIX/lib:${LD_LIBRARY_PATH:-}"
fi
if [ "$EIGEN_MODE" = source ]; then
    export PKG_CONFIG_PATH="$EIGEN_PREFIX/share/pkgconfig:${PKG_CONFIG_PATH:-}"
fi
if [ "$PETSC_MODE" = source ]; then
    export PKG_CONFIG_PATH="$PETSC_PREFIX/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
    export LD_LIBRARY_PATH="$PETSC_PREFIX/lib:${LD_LIBRARY_PATH:-}"
    # Only advertise PETSC_DIR once the tree exists: PETSc's own configure
    # rejects a PETSC_DIR that points to a missing directory.
    [ ! -d "$PETSC_PREFIX" ] || export PETSC_DIR="$PETSC_PREFIX"
else
    petsc_libdir=$(pkg-config --variable=libdir PETSc 2>/dev/null || true)
    [ -z "$petsc_libdir" ] || export LD_LIBRARY_PATH="$petsc_libdir:${LD_LIBRARY_PATH:-}"
    unset petsc_libdir
fi
if [ "$SLEPC_MODE" = source ]; then
    export PKG_CONFIG_PATH="$SLEPC_PREFIX/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
    export LD_LIBRARY_PATH="$SLEPC_PREFIX/lib:${LD_LIBRARY_PATH:-}"
    [ ! -d "$SLEPC_PREFIX" ] || export SLEPC_DIR="$SLEPC_PREFIX"
fi
if [ "$PRECICE_MODE" = source ]; then
    export PKG_CONFIG_PATH="$PRECICE_PREFIX/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
    export LD_LIBRARY_PATH="$PRECICE_PREFIX/lib:${LD_LIBRARY_PATH:-}"
    export PATH="$PRECICE_PREFIX/bin:$PATH"
else
    precice_libdir=$(pkg-config --variable=libdir libprecice 2>/dev/null || true)
    [ -z "$precice_libdir" ] || export LD_LIBRARY_PATH="$precice_libdir:${LD_LIBRARY_PATH:-}"
    unset precice_libdir
fi

log()
{
    printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$LOG"
}

die()
{
    log "ERROR: $*"
    exit 1
}

need()
{
    command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1 (see docs/dependencies.md)"
}

# Download with retries (CI runners hit transient failures; old curl has no
# --retry-all-errors, hence the loop).
fetch()  # fetch <url> <output file>
{
    local i
    for i in 1 2 3 4 5; do
        # LD_LIBRARY_PATH may point at conda libs: the system curl would load a
        # mismatched libcurl ("feature not built-in"). Run it with a clean loader path.
        env -u LD_LIBRARY_PATH curl -fsSL --connect-timeout 30 "$1" -o "$2" && return 0
        log "fetch: attempt $i failed for $1"
        rm -f "$2"; sleep $((i * 10))
    done
    return 1
}

# One name per line, comments and blanks dropped.
list()  # list <file> [extra words...]
{
    local f="$1"; shift
    { grep -vE '^\s*(#|$)' "$SCRIPTS_DIR/$f"; printf '%s\n' "$@"; } | grep -v '^$' || true
}

# apps.list plus EXTRA_APPS (whitespace-separated).
app_names()
{
    local a
    list apps.list
    for a in $EXTRA_APPS; do printf '%s\n' "$a"; done
}

# Source the tree's own environment, then redirect what must not collide with
# another OpenFOAM on this machine.
foam_env()
{
    [ -f "$FOAM_TREE/etc/bashrc" ] || die "no $FOAM_TREE/etc/bashrc (run openfoam-clone.sh)"
    # etc/bashrc reads unset variables and returns non-zero on normal paths: it
    # cannot run under `set -eu`. The label size is an argument because the
    # tree defaults to Int32.
    set +eu
    # shellcheck disable=SC1091
    . "$FOAM_TREE/etc/bashrc" "WM_LABEL_SIZE=$FOAM_LABEL_SIZE"
    set -eu
    export WM_PROJECT_DIR="$FOAM_TREE"
    export WM_NCOMPPROCS
    command -v mpicc >/dev/null 2>&1 \
        || die "no mpicc on PATH (MPI_MODE=$MPI_MODE): run 'make configure' and 'make deps'"

    [ "${WM_LABEL_SIZE:-}" = "$FOAM_LABEL_SIZE" ] \
        || die "WM_LABEL_SIZE=${WM_LABEL_SIZE:-unset}, wanted $FOAM_LABEL_SIZE"

    # Plugins go to a private prefix (the default FOAM_USER_LIBBIN is shared).
    export FOAM_USER_LIBBIN="$PLUGINS_BUILD/platforms/$WM_OPTIONS/lib"
    export FOAM_USER_APPBIN="$PLUGINS_BUILD/platforms/$WM_OPTIONS/bin"
    mkdir -p "$FOAM_USER_LIBBIN" "$FOAM_USER_APPBIN"

    # foamEtcFile looks in $WM_PROJECT_SITE/etc before the tree's own etc/: the
    # config.sh/{scotch,metis,FFTW} written by deps-site.sh live there.
    export WM_PROJECT_SITE="$EXT_PREFIX/site"
    export LD_LIBRARY_PATH="$FOAM_USER_LIBBIN:$EXT_PREFIX/scotch/lib:$EXT_PREFIX/metis/lib:$EXT_PREFIX/fftw/lib64:${LD_LIBRARY_PATH:-}"

    log "env: $WM_PROJECT $WM_PROJECT_VERSION $WM_OPTIONS"
}
