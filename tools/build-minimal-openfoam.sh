#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Reduced OpenFOAM build for the plugins in this repository.
#
# Why: the plugins need ~20 libraries and ~20 applications, not the ~1000
# targets of a full OpenFOAM build. See the plan for the
# evidence (every library below comes from a Make/options or a case dictionary)
# and for the acceptance criteria this script is meant to satisfy.
#
# Usage:
#   tools/build-minimal-openfoam.sh                # clone + check + build + pack
#   tools/build-minimal-openfoam.sh src            # one stage (repeatable)
#   tools/build-minimal-openfoam.sh --list-apps    # print the app set
#   tools/build-minimal-openfoam.sh clean
#
#   tools/build-minimal-openfoam.sh configure      # detect system deps, write build.conf
#
# `configure` decides, per dependency, between the system copy and a build from
# source (into $EXT_PREFIX). It checks what the build needs, not just presence:
# scotch and metis must have 64-bit integers, which distro packages usually do
# not. PREFER=source forces everything from source (use it for releases);
# WITH_SCOTCH|WITH_METIS|WITH_FFTW=system|source overrides one dependency.
#
# Environment:
#   FOAM_TAG     OpenFOAM tag to build          (default OpenFOAM-v2606)
#   FOAM_TREE     checkout directory             (default $HOME/src/openfoam-min)  (not FOAM_SRC: etc/bashrc overwrites that name)
#   PLUGINS_DIR  the plugins repository         (default ../openfoam-fsi-plugins)
#   DIST         tarball output directory       (default $PWD/dist)
#   FOAM_LABEL_SIZE  32|64                      (default 64: preCICE and the
#                plugins are validated against Int64)
#   EXT_PREFIX   scotch/metis/fftw install      (default $FOAM_TREE/../openfoam-min-ext)
#   EXTRA_APPS   extra applications to build    (default none)
#   WM_NCOMPPROCS parallel compile jobs         (default: nproc)
#   DEV_ONLY=1   skip the tarball stage
#
# Local PC build (no module system, no Slurm). An MPI toolchain must already be
# on PATH (mpicc, mpirun): on Fedora, `module load mpi/openmpi` or put
# /usr/lib64/openmpi/bin first.
#
# Notes:
#   * Plugins are built into $FOAM_TREE/../openfoam-min-plugins, never into
#     ~/OpenFOAM/$USER-*: FOAM_USER_LIBBIN is redirected so that another
#     OpenFOAM install on this machine cannot collide with (or be polluted by)
#     these libraries.
#   * This script is bash: it sources the OpenFOAM tree's own etc/bashrc, which
#     is bash-only. That is why it is not POSIX sh like the plugin Allwmake
#     scripts.
#   * src/ is built whole. Do not "optimise" it into a hand-picked list before
#     the closure has been validated: wmake does not resolve dependencies, and
#     the failure mode of a missing library is either an undefined symbol or a
#     silently different result. See stage 'src' below.
#   * The tarball is a GPL-3.0 binary distribution. SOURCE.txt records the exact
#     tag and patch that produced it; keep it next to the tarball.

set -euo pipefail

FOAM_TAG="${FOAM_TAG:-OpenFOAM-v2606}"
FOAM_LABEL_SIZE="${FOAM_LABEL_SIZE:-64}"
FOAM_TREE="${FOAM_TREE:-$HOME/src/openfoam-min}"
DIST="${DIST:-$PWD/dist}"
WM_NCOMPPROCS="${WM_NCOMPPROCS:-$(nproc)}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PLUGINS_DIR="${PLUGINS_DIR:-$REPO_DIR/../openfoam-fsi-plugins}"
PLUGINS_BUILD="${PLUGINS_BUILD:-$(dirname "$FOAM_TREE")/openfoam-min-plugins}"
EXTRA_APPS="${EXTRA_APPS:-}"
# Decomposition/FFT libraries are built from source, all with 64-bit integers,
# because the distro packages are 32-bit (Fedora's scotch has SCOTCH_Num=int,
# and have_scotch refuses it when WM_LABEL_SIZE=64).
EXT_PREFIX="${EXT_PREFIX:-$(dirname "$FOAM_TREE")/openfoam-min-ext}"
SCOTCH_REF="${SCOTCH_REF:-v7.0.18}"
METIS_URL="${METIS_URL:-https://karypis.github.io/glaros/files/sw/metis/metis-5.1.0.tar.gz}"
FFTW_URL="${FFTW_URL:-https://fftw.org/fftw-3.3.10.tar.gz}"
LOG="$REPO_DIR/build-minimal-openfoam.log"
CONF="${BUILD_CONF:-$REPO_DIR/build.conf}"

# Per-dependency decision, written by the `configure` stage: system | source.
# Override any of them from the environment (WITH_SCOTCH=source ...) or load
# the saved result. Default when nothing is configured: build from source, so a
# machine without the packages still works.
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
SCOTCH_MODE="${WITH_SCOTCH:-${SCOTCH_MODE:-source}}"
METIS_MODE="${WITH_METIS:-${METIS_MODE:-source}}"
FFTW_MODE="${WITH_FFTW:-${FFTW_MODE:-source}}"

# Libraries every plugin Make/options asks for, plus the runtime-only ones
# (functionObjects, parallel decompose) that come from the case dictionaries.
# Only used to verify that the build produced them. libOSspecific is a static
# object (libOSspecific.o) and libPstream lives in lib/sys-openmpi/: both are
# checked separately in stage_libs_check, not listed here.
EXPECTED_LIBS="
libOpenFOAM
libmeshTools
libfileFormats
libdecompositionMethods
libscotchDecomp
libptscotchDecomp
libmetisDecomp
libsurfMesh
libfiniteVolume
libfvOptions
libsampling
libdynamicMesh
libfvMotionSolvers
libdynamicFvMesh
liboverset
libincompressibleTransportModels
libturbulenceModels
libincompressibleTurbulenceModels
libimmiscibleIncompressibleTwoPhaseMixture
libfieldFunctionObjects
libforces
libutilityFunctionObjects
"

# Applications actually referenced by the plugins repository (grep -w over its
# cases and scripts, 2026-12-04). Measured, not guessed: the earlier list had 10
# names with zero references (surfaceFeatureExtract, setFields, foamToVTK,
# mapFields, renumberMesh, mergeMeshes, surfaceCheck, foamListTimes, ...) and was
# missing extrudeMesh. Add more per run with EXTRA_APPS="foamToVTK setFields".
APPS="
pimpleFoam
simpleFoam
blockMesh
checkMesh
snappyHexMesh
topoSet
extrudeMesh
decomposePar
reconstructPar
postProcess
transformPoints
refineMesh
foamDictionary
$EXTRA_APPS
"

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
    command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"
}

# ---------------------------------------------------------------- stages ----


# -------------------------------------------------------------- configure ----
# Each detect_* prints "system" or "source: <reason>" and never fails.

find_header()  # find_header <name> <dirs...> -> first existing path
{
    local name="$1" d; shift
    for d in "$@"; do [ -f "$d/$name" ] && { printf '%s\n' "$d/$name"; return 0; }; done
    return 1
}

SYS_INC="/usr/include /usr/local/include /usr/include/scotch /usr/include/openmpi-x86_64 /usr/include/openmpi-x86_64/scotch /usr/include/x86_64-linux-gnu /usr/include/x86_64-linux-gnu/openmpi"
SYS_LIB="/usr/lib64 /usr/lib /usr/local/lib /usr/lib/x86_64-linux-gnu /usr/lib64/openmpi/lib"

find_lib()  # find_lib <libname-without-lib-or-ext>
{
    local d
    for d in $SYS_LIB; do
        for f in "$d"/lib"$1".so "$d"/lib"$1".so.*; do
            [ -e "$f" ] && return 0
        done
    done
    return 1
}

detect_scotch()
{
    local h
    # shellcheck disable=SC2086
    h=$(find_header scotch.h $SYS_INC) || { echo "source: no scotch.h"; return; }
    grep -Eq 'typedef +(int64_t|long) +SCOTCH_Num' "$h" \
        || { echo "source: $h has 32-bit SCOTCH_Num (need 64)"; return; }
    # shellcheck disable=SC2086
    find_header ptscotch.h $SYS_INC >/dev/null \
        || { echo "source: no ptscotch.h"; return; }
    if ! find_lib scotch || ! find_lib ptscotch; then
        echo "source: no libscotch/libptscotch"; return
    fi
    echo system
}

detect_metis()
{
    local h
    # shellcheck disable=SC2086
    h=$(find_header metis.h $SYS_INC) || { echo "source: no metis.h (a metis64.h package is not found by OpenFOAM)"; return; }
    grep -Eq '^#define +IDXTYPEWIDTH +64' "$h" \
        || { echo "source: $h has 32-bit idx_t (need 64)"; return; }
    find_lib metis || { echo "source: no libmetis"; return; }
    echo system
}

detect_fftw()
{
    # shellcheck disable=SC2086
    find_header fftw3.h $SYS_INC >/dev/null || { echo "source: no fftw3.h"; return; }
    find_lib fftw3 || { echo "source: no libfftw3"; return; }
    echo system
}

stage_configure()
{
    local prefer="${PREFER:-system}"
    local d res
    log "configure: PREFER=$prefer"
    {
        echo "# Written by 'build-minimal-openfoam.sh configure' on $(date -u +%Y-%m-%dT%H:%M:%SZ)."
        echo "# Edit freely or override with WITH_<DEP>=system|source."
    } > "$CONF"
    for d in scotch metis fftw; do
        res=$("detect_$d")
        if [ "$prefer" = source ]; then
            res="source: PREFER=source"
        fi
        log "configure: $d -> $res"
        printf '%s_MODE=%s\n' "$(printf '%s' "$d" | tr '[:lower:]' '[:upper:]')" "${res%%:*}" >> "$CONF"
    done
    log "configure: wrote $CONF"
    # MPI and the toolchain are not built from source yet (planned for release
    # builds): they are required from the system and checked by `check`.
}

# ----------------------------------------------------------- dependencies ----
# Built once into $EXT_PREFIX; every step is skipped if its result exists.

dep_scotch()
{
    local dst="$EXT_PREFIX/scotch"
    [ -f "$dst/lib/libptscotch.so" ] && { log "deps: scotch already built"; return 0; }
    local srcdir="$EXT_PREFIX/src/scotch"
    mkdir -p "$EXT_PREFIX/src"
    [ -d "$srcdir/.git" ] || git clone --depth 1 --branch "$SCOTCH_REF" \
        https://gitlab.inria.fr/scotch/scotch.git "$srcdir" >>"$LOG" 2>&1 \
        || die "scotch: clone failed (see $LOG)"
    log "deps: scotch $SCOTCH_REF (INTSIZE=64, with ptscotch)"
    cmake -S "$srcdir" -B "$srcdir/build" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$dst" -DCMAKE_INSTALL_LIBDIR=lib \
        -DBUILD_SHARED_LIBS=ON -DINTSIZE=64 -DBUILD_PTSCOTCH=ON \
        -DBUILD_LIBESMUMPS=OFF -DBUILD_LIBSCOTCHMETIS=OFF \
        -DBUILD_FORTRAN=OFF >>"$LOG" 2>&1 || die "scotch: cmake failed (see $LOG)"
    cmake --build "$srcdir/build" -j "$WM_NCOMPPROCS" >>"$LOG" 2>&1 \
        || die "scotch: build failed (see $LOG)"
    cmake --install "$srcdir/build" >>"$LOG" 2>&1 || die "scotch: install failed"
    grep -Eq 'typedef +(int64_t|long) +SCOTCH_Num' "$dst/include/scotch.h" \
        || die "scotch: SCOTCH_Num is not 64-bit in $dst/include/scotch.h"
}

dep_metis()
{
    local dst="$EXT_PREFIX/metis"
    [ -f "$dst/lib/libmetis.so" ] && { log "deps: metis already built"; return 0; }
    mkdir -p "$EXT_PREFIX/src"
    local srcdir="$EXT_PREFIX/src/metis-5.1.0"
    if [ ! -d "$srcdir" ]; then
        curl -fsSL "$METIS_URL" -o "$EXT_PREFIX/src/metis.tar.gz" \
            || die "metis: download failed"
        tar -C "$EXT_PREFIX/src" -xzf "$EXT_PREFIX/src/metis.tar.gz"
    fi
    log "deps: metis 5.1.0 (IDXTYPEWIDTH=64)"
    sed -i 's/^#define IDXTYPEWIDTH .*/#define IDXTYPEWIDTH 64/' "$srcdir/include/metis.h"
    grep -q '^#define IDXTYPEWIDTH 64' "$srcdir/include/metis.h" \
        || die "metis: could not set IDXTYPEWIDTH=64"
    # metis 5.1.0 predates cmake 4, which rejects its `cmake_minimum_required
    # (VERSION 2.8)` (the CMAKE_POLICY_VERSION_MINIMUM env var is not honoured
    # through its Makefile). Raise the declared minimum in our extracted copy.
    find "$srcdir" -name CMakeLists.txt -exec \
        sed -i -E 's/(cmake_minimum_required *\( *VERSION) *[0-9.]+/\1 3.5/I' {} +
    ( cd "$srcdir" && make config shared=1 prefix="$dst" \
        && make -j "$WM_NCOMPPROCS" install ) >>"$LOG" 2>&1 \
        || die "metis: build failed (see $LOG)"
}

dep_fftw()
{
    local dst="$EXT_PREFIX/fftw"
    [ -f "$dst/lib64/libfftw3.so" ] && { log "deps: fftw already built"; return 0; }
    mkdir -p "$EXT_PREFIX/src"
    local srcdir="$EXT_PREFIX/src/fftw-3.3.10"
    if [ ! -d "$srcdir" ]; then
        curl -fsSL "$FFTW_URL" -o "$EXT_PREFIX/src/fftw.tar.gz" \
            || die "fftw: download failed"
        tar -C "$EXT_PREFIX/src" -xzf "$EXT_PREFIX/src/fftw.tar.gz"
    fi
    log "deps: fftw 3.3.10"
    ( cd "$srcdir" && ./configure --prefix="$dst" --libdir="$dst/lib64" \
        --enable-shared --disable-static --enable-threads \
        && make -j "$WM_NCOMPPROCS" && make install ) >>"$LOG" 2>&1 \
        || die "fftw: build failed (see $LOG)"
}

stage_deps()
{
    log "deps: scotch=$SCOTCH_MODE metis=$METIS_MODE fftw=$FFTW_MODE"
    [ "$SCOTCH_MODE" = source ] && dep_scotch
    [ "$METIS_MODE" = source ] && dep_metis
    [ "$FFTW_MODE" = source ] && dep_fftw

    # Point the tree at them without editing its own etc/ (see foam_env).
    # "system" is the value the tree's have_* scripts take for a system search.
    local cfg="$EXT_PREFIX/site/etc/config.sh"
    mkdir -p "$cfg"
    local sp mp fp
    if [ "$SCOTCH_MODE" = source ]; then sp="$EXT_PREFIX/scotch"; else sp=system; fi
    if [ "$METIS_MODE" = source ]; then mp="$EXT_PREFIX/metis"; else mp=system; fi
    if [ "$FFTW_MODE" = source ]; then fp="$EXT_PREFIX/fftw"; else fp=/usr; fi
    printf 'export SCOTCH_ARCH_PATH="%s"\n' "$sp" > "$cfg/scotch"
    printf 'export METIS_ARCH_PATH="%s"\n'  "$mp" > "$cfg/metis"
    printf 'export FFTW_ARCH_PATH="%s"\n'   "$fp" > "$cfg/FFTW"

    # Verify with the tree's own detection, not by assumption: a silent
    # "skip scotch" is exactly the failure this stage exists to prevent.
    foam_env
    local out
    out=$(
        set +eu
        # shellcheck disable=SC1091
        . "$FOAM_TREE/wmake/scripts/have_scotch"
        # shellcheck disable=SC1091
        . "$FOAM_TREE/wmake/scripts/have_metis"
        have_scotch;   hs=$HAVE_SCOTCH
        have_ptscotch; hp=$HAVE_PTSCOTCH
        have_metis;    hm=$HAVE_METIS
        echo "scotch=$hs ptscotch=$hp metis=$hm"
    ) 2>&1
    log "deps: detection -> $(printf '%s' "$out" | tr '\n' ' ')"
    case "$out" in
        *"scotch=true ptscotch=true metis=true"*) ;;
        *) die "deps: the tree does not detect the 64-bit scotch/ptscotch/metis (see above)" ;;
    esac
}

stage_check()
{
    need git
    need g++
    need flex
    need tar
    need xz
    need cmake
    need make
    need curl
    need bison
    need mpicc
    need mpirun

    # v2606 is C++14 (gcc >= 7.5). Very new compilers (> 15) are untested
    # against this tag: if src/ fails to compile, that is the first suspect.
    local gccmajor
    gccmajor=$(g++ -dumpversion | cut -d. -f1)
    [ "$gccmajor" -ge 8 ] || die "g++ $gccmajor is too old for $FOAM_TAG (need >= 7.5)"
    [ -d "$PLUGINS_DIR" ] || die "plugins repository not found: $PLUGINS_DIR (set PLUGINS_DIR)"

    if [ ! -d "$FOAM_TREE/etc" ]; then
        log "check: $FOAM_TREE not cloned yet (run the clone stage)"
        return 0
    fi

    # An OpenFOAM environment pointing somewhere else silently mixes ABIs.
    if [ -n "${WM_PROJECT_DIR:-}" ] && [ "${WM_PROJECT_DIR}" != "$FOAM_TREE" ]; then
        die "WM_PROJECT_DIR=$WM_PROJECT_DIR but FOAM_TREE=$FOAM_TREE (unset the module first)"
    fi

    mkdir -p "$(dirname "$FOAM_TREE")"
    avail=$(df -Pk "$(dirname "$FOAM_TREE")" | awk 'NR==2 {print $4}')
    if [ "$avail" -lt 10000000 ]; then
        die "need >= 10 GB free next to $FOAM_TREE, have $((avail / 1024)) MB"
    fi

    log "check: ok (free space $((avail / 1024)) MB, $WM_NCOMPPROCS jobs)"
}

stage_clone()
{
    if [ -d "$FOAM_TREE/.git" ]; then
        log "clone: $FOAM_TREE already present"
        return 0
    fi
    git clone --depth 1 --branch "$FOAM_TAG" \
        https://gitlab.com/openfoam/core/openfoam.git "$FOAM_TREE"
    git -C "$FOAM_TREE" rev-parse HEAD > "$FOAM_TREE/.build-commit"
}

# Source the tree's own environment, overriding anything the caller had.
foam_env()
{
    [ -f "$FOAM_TREE/etc/bashrc" ] || die "no $FOAM_TREE/etc/bashrc (run the clone stage)"
    # etc/bashrc reads unset variables and returns non-zero in normal paths:
    # it cannot run under `set -u` / `set -e`. The label size is passed as an
    # argument because the tree defaults to Int32, which is not the ABI the
    # plugins and preCICE were validated against.
    set +eu
    # shellcheck disable=SC1091
    . "$FOAM_TREE/etc/bashrc" "WM_LABEL_SIZE=$FOAM_LABEL_SIZE"
    set -eu
    export WM_PROJECT_DIR="$FOAM_TREE"
    export WM_NCOMPPROCS

    [ "${WM_LABEL_SIZE:-}" = "$FOAM_LABEL_SIZE" ] \
        || die "WM_LABEL_SIZE=${WM_LABEL_SIZE:-unset}, wanted $FOAM_LABEL_SIZE"
    [ "$WM_PROJECT_DIR" = "$FOAM_TREE" ] || die "etc/bashrc moved WM_PROJECT_DIR"

    # Plugins go to a private prefix: the default FOAM_USER_LIBBIN is shared
    # with any other OpenFOAM of the same version installed on this machine.
    export FOAM_USER_LIBBIN="$PLUGINS_BUILD/platforms/$WM_OPTIONS/lib"
    export FOAM_USER_APPBIN="$PLUGINS_BUILD/platforms/$WM_OPTIONS/bin"
    mkdir -p "$FOAM_USER_LIBBIN" "$FOAM_USER_APPBIN"
    export LD_LIBRARY_PATH="$FOAM_USER_LIBBIN:${LD_LIBRARY_PATH:-}"

    # foamEtcFile looks in $WM_PROJECT_SITE/etc before the tree's own etc/:
    # the config.sh/{scotch,metis,FFTW} written by stage_deps live there, so
    # the upstream files stay untouched.
    export WM_PROJECT_SITE="$EXT_PREFIX/site"
    export LD_LIBRARY_PATH="$EXT_PREFIX/scotch/lib:$EXT_PREFIX/metis/lib:$EXT_PREFIX/fftw/lib64:${LD_LIBRARY_PATH:-}"

    log "env: $WM_PROJECT $WM_PROJECT_VERSION $WM_OPTIONS"
}

stage_wmake()
{
    foam_env
    log "wmake: building the build system"
    "$FOAM_TREE/wmake/src/Allmake" >>"$LOG" 2>&1 || die "wmake tools failed (see $LOG)"
}

# src/ is built whole on purpose. The ordered subset in the plan (§2.1) is what a *distribution* should contain, but the
# compile order must be validated against a real tree before it is trusted:
# wmake does not resolve inter-library dependencies.
stage_src()
{
    stage_deps
    foam_env
    local start; start=$(date +%s)
    log "src: building all of src/ (this is the expensive stage)"
    ( cd "$FOAM_TREE/src" && ./Allwmake -j -s -q ) >>"$LOG" 2>&1
    log "src: done in $(( $(date +%s) - start ))s"
}

# Resolve an application name to its directory. Names, not paths: the tree
# moved solvers into the modular layout in v2312 and the paths are not stable
# across releases, but the executable names are.
app_dir()
{
    # A directory named like the app is not enough: require a Make/files that
    # declares it as the executable, so a same-named library or test dir
    # cannot win.
    local d
    while IFS= read -r d; do
        if grep -Eq "^EXE[[:space:]]*=.*/$1[[:space:]]*\$" "$d/Make/files" 2>/dev/null; then
            printf '%s\n' "$d"
            return 0
        fi
    done < <(find "$FOAM_TREE/applications" -type d -name "$1")
}

stage_apps()
{
    foam_env
    local missing=""
    local dir
    for app in $APPS; do
        dir=$(app_dir "$app")
        if [ -z "$dir" ]; then
            missing="$missing $app"
        else
            log "apps: $app -> ${dir#"$FOAM_TREE"/}"
        fi
    done
    [ -z "$missing" ] || die "applications not found in this tag:$missing"

    for app in $APPS; do
        dir=$(app_dir "$app")
        log "apps: building $app"
        if ! ( cd "$dir" && wmake -j ) >>"$LOG" 2>&1; then
            die "wmake failed for $app (see $LOG)"
        fi
    done
}

stage_libs_check()
{
    foam_env
    local libdir="$FOAM_TREE/platforms/$WM_OPTIONS/lib"
    local missing=""
    for lib in $EXPECTED_LIBS; do
        [ -f "$libdir/$lib.so" ] || missing="$missing $lib"
    done
    # Not plain .so files in lib/: see the note above EXPECTED_LIBS.
    [ -f "$libdir/libOSspecific.o" ] || missing="$missing libOSspecific.o"
    [ -f "$libdir/sys-openmpi/libPstream.so" ] || missing="$missing sys-openmpi/libPstream.so"
    [ -z "$missing" ] || die "libraries not produced:$missing"
    # shellcheck disable=SC2086
    set -- $EXPECTED_LIBS
    log "libs: all $# expected libraries present"
}

stage_plugins()
{
    foam_env
    log "plugins: building $PLUGINS_DIR into $FOAM_USER_LIBBIN"
    ( cd "$PLUGINS_DIR" && ./Allwmake ) >>"$LOG" 2>&1 || die "plugin build failed (see $LOG)"

    local bad=""
    for so in "$FOAM_USER_LIBBIN"/libsolidBodyDisplacementLaplacianZoneFvMotionSolver.so \
              "$FOAM_USER_LIBBIN"/libdynamicOversetZoneDisplacementFvMesh.so \
              "$FOAM_USER_LIBBIN"/libfsiOmega.so \
              "$FOAM_USER_LIBBIN"/libpreciceAdapterFunctionObject.so \
              "$FOAM_USER_LIBBIN"/libturbinesFoam.so
    do
        [ -f "$so" ] || { bad="$bad $(basename "$so")(absent)"; continue; }
        if ldd -r "$so" 2>&1 | grep -q "undefined symbol"; then
            bad="$bad $(basename "$so")(undefined)"
        fi
    done
    [ -z "$bad" ] || die "plugin link check failed:$bad"
    log "plugins: 5 libraries built, no undefined symbols"
}

# Binary distribution under GPL-3.0: ship the licence, the notices and a pointer
# to the corresponding source. The tree itself must not be called OpenFOAM
# (trademark), hence the neutral prefix name.
stage_tarball()
{
    foam_env
    local name="aeroelast-cfd"
    local version
    version="$FOAM_TAG-$(git -C "$FOAM_TREE" rev-parse --short HEAD)"
    local root="$DIST/$name-$version"
    local prefix="$root/opt/$name"

    log "tarball: staging $root"
    rm -rf "$root"
    mkdir -p "$prefix"/{bin,etc,platforms/"$WM_OPTIONS"/{bin,lib}}

    cp -a "$FOAM_TREE/etc/." "$prefix/etc/"
    cp -a "$FOAM_TREE/bin/." "$prefix/bin/"
    # Only the applications that were actually built, not every leftover binary.
    for app in $APPS; do
        find "$FOAM_TREE/platforms/$WM_OPTIONS/bin" -maxdepth 1 -name "$app" \
            -exec cp -a {} "$prefix/platforms/$WM_OPTIONS/bin/" \;
    done
    # Library closure of those applications plus the plugin dependencies.
    cp -a "$FOAM_TREE/platforms/$WM_OPTIONS/lib/." "$prefix/platforms/$WM_OPTIONS/lib/"
    # scotch/metis/fftw built by stage_deps (64-bit): flat next to the OpenFOAM libs.
    # System-provided ones are not bundled here (a release build uses
    # PREFER=source so that everything is).
    for d in "$EXT_PREFIX"/scotch/lib "$EXT_PREFIX"/metis/lib "$EXT_PREFIX"/fftw/lib64; do
        [ -d "$d" ] && cp -a "$d"/lib*.so* "$prefix/platforms/$WM_OPTIONS/lib/"
    done
    # The plugins are part of the distribution (and of its corresponding source).
    [ -d "$FOAM_USER_LIBBIN" ] || die "tarball: no plugin libraries in $FOAM_USER_LIBBIN (run the plugins stage)"
    cp -a "$FOAM_USER_LIBBIN/." "$prefix/platforms/$WM_OPTIONS/lib/"

    # The licence file name varies by release (COPYING, LICENSE.md): ship
    # whichever the tree has, and fail if it has none.
    local lic=""
    for f in COPYING LICENSE.md LICENSE; do
        [ -f "$FOAM_TREE/$f" ] && { lic="$f"; break; }
    done
    [ -n "$lic" ] || die "tarball: no licence file in $FOAM_TREE"
    cp "$FOAM_TREE/$lic" "$prefix/$lic"

    # GPL corresponding source for what is not upstream: the plugins, at the
    # exact commit that was built, without build products.
    local plugins_rev="unversioned"
    if git -C "$PLUGINS_DIR" rev-parse --git-dir >/dev/null 2>&1; then
        plugins_rev=$(git -C "$PLUGINS_DIR" rev-parse HEAD)
        git -C "$PLUGINS_DIR" diff --quiet HEAD -- \
            || log "tarball: WARNING plugins repo has uncommitted changes; the source archive is HEAD, not the build"
        git -C "$PLUGINS_DIR" archive --format=tar --prefix=openfoam-fsi-plugins/ HEAD \
            | xz > "$root/openfoam-fsi-plugins-src.tar.xz"
    else
        tar -C "$(dirname "$PLUGINS_DIR")" --exclude=.git --exclude='platforms' \
            -cJf "$root/openfoam-fsi-plugins-src.tar.xz" "$(basename "$PLUGINS_DIR")"
    fi

    cat > "$prefix/NOTICE" <<'EOF'
This distribution is a reduced build of OpenFOAM (GPL-3.0-or-later).
It is NOT OpenFOAM as distributed by OpenCFD Ltd or the OpenFOAM Foundation.
"OpenFOAM" is a registered trade mark; the name is used here descriptively only.
Bundled third-party libraries (built from source, 64-bit integers): SCOTCH and
PT-SCOTCH (CeCILL-C), METIS 5.1.0 (Apache-2.0), FFTW 3.3.10 (GPL-2.0-or-later).
EOF

    {
        echo "tag:        $FOAM_TAG"
        echo "commit:     $(git -C "$FOAM_TREE" rev-parse HEAD)"
        echo "platform:   $WM_OPTIONS"
        echo "plugins:    $plugins_rev (openfoam-fsi-plugins-src.tar.xz)"
        echo "compiler:   $(${WM_CXX:-g++} --version | head -1)"
        echo "date:       $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "app set:"
        for app in $APPS; do echo "  $app"; done
        echo
        echo "Corresponding source: https://gitlab.com/openfoam/core/openfoam at the"
        echo "commit above, plus openfoam-fsi-plugins-src.tar.xz and the patch(es)"
        echo "next to this tarball, if any."
    } > "$prefix/SOURCE.txt"

    if [ -d "$DIST/patches" ]; then
        cp -a "$DIST/patches" "$root/patches"
    fi

    log "tarball: compressing"
    tar -C "$DIST" -cJf "$DIST/$name-$version.tar.xz" "$(basename "$root")"
    log "tarball: $DIST/$name-$version.tar.xz ($(du -h "$DIST/$name-$version.tar.xz" | cut -f1))"
}

stage_clean()
{
    [ -f "$FOAM_TREE/Allwclean" ] || die "nothing to clean at $FOAM_TREE"
    foam_env
    ( cd "$FOAM_TREE" && ./Allwclean ) >>"$LOG" 2>&1
    log "clean: $FOAM_TREE"
}

# ------------------------------------------------------------------ main ----

case "${1:-all}" in
    --list-apps) for app in $APPS; do echo "$app"; done ;;
    check)   stage_check ;;
    configure) stage_check; stage_configure ;;
    deps)    stage_check; stage_deps ;;
    clone)   stage_check; stage_clone ;;
    src)     stage_check; stage_clone; stage_wmake; stage_src ;;
    apps)    stage_check; stage_clone; stage_apps ;;
    libs)    stage_libs_check ;;
    plugins) stage_plugins ;;
    tarball) stage_tarball ;;
    clean)   stage_clean ;;
    all)
        stage_check
        stage_clone
        stage_wmake
        stage_src
        stage_apps
        stage_libs_check
        stage_plugins
        [ "${DEV_ONLY:-0}" = 1 ] || stage_tarball
        ;;
    *) die "unknown stage '$1' (see the header for the list)" ;;
esac
