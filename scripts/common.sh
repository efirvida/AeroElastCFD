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
#     DIST           release output           (default $BUILD_ROOT/dist)
#     LOG            build log                (default $BUILD_ROOT/build.log)
#   PLUGINS_DIR    plugins repository         (default ../openfoam-fsi-plugins)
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
PLUGINS_DIR="${PLUGINS_DIR:-$REPO_DIR/../openfoam-fsi-plugins}"
PLUGINS_BUILD="${PLUGINS_BUILD:-$BUILD_ROOT/plugins}"
DIST="${DIST:-$BUILD_ROOT/dist}"
WM_NCOMPPROCS="${WM_NCOMPPROCS:-$(nproc)}"
EXTRA_APPS="${EXTRA_APPS:-}"
LOG="${LOG:-$BUILD_ROOT/build.log}"
mkdir -p "$BUILD_ROOT"
CONF="${BUILD_CONF:-$REPO_DIR/build.conf}"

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
SCOTCH_MODE="${WITH_SCOTCH:-${SCOTCH_MODE:-source}}"
METIS_MODE="${WITH_METIS:-${METIS_MODE:-source}}"
FFTW_MODE="${WITH_FFTW:-${FFTW_MODE:-source}}"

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
