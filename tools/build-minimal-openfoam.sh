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
# Environment:
#   FOAM_TAG     OpenFOAM tag to build          (default OpenFOAM-v2506)
#   FOAM_SRC     checkout directory             (default $HOME/src/openfoam-min)
#   DIST         tarball output directory       (default $PWD/dist)
#   WM_NCOMPPROCS parallel compile jobs         (default: nproc)
#   DEV_ONLY=1   skip the tarball stage
#
# Notes:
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

FOAM_TAG="${FOAM_TAG:-OpenFOAM-v2506}"
FOAM_SRC="${FOAM_SRC:-$HOME/src/openfoam-min}"
DIST="${DIST:-$PWD/dist}"
WM_NCOMPPROCS="${WM_NCOMPPROCS:-$(nproc)}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
LOG="$REPO_DIR/build-minimal-openfoam.log"

# Libraries every plugin Make/options asks for, plus the runtime-only ones
# (functionObjects, parallel decompose) that come from the case dictionaries.
# Only used to verify that the build produced them.
EXPECTED_LIBS="
libOpenFOAM
libOSspecific
libPstream
libmeshTools
libfileFormats
libtriSurface
libsurfMesh
libfiniteVolume
libfvOptions
libsampling
libdynamicMesh
libfvMotionSolver
libfvMotionSolvers
libdynamicFvMesh
liboverset
libturbulenceModels
libincompressibleTurbulenceModels
libimmiscibleIncompressibleTwoPhaseMixture
libfieldFunctionObjects
libforces
libutilityFunctionObjects
"

# Applications actually invoked by the cases in this repository (grep over the
# controlDict/scripts) plus what a validation campaign needs around them.
APPS="
pimpleFoam
simpleFoam
blockMesh
checkMesh
snappyHexMesh
surfaceFeatureExtract
setFields
topoSet
decomposePar
reconstructPar
postProcess
foamToVTK
transformPoints
refineMesh
mapFields
foamDictionary
renumberMesh
mergeMeshes
surfaceCheck
foamListTimes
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

stage_check()
{
    need git
    need g++
    need flex
    need tar
    need xz

    if [ ! -d "$FOAM_SRC/etc" ]; then
        log "check: $FOAM_SRC not cloned yet (run the clone stage)"
        return 0
    fi

    # An OpenFOAM environment pointing somewhere else silently mixes ABIs.
    if [ -n "${WM_PROJECT_DIR:-}" ] && [ "${WM_PROJECT_DIR}" != "$FOAM_SRC" ]; then
        die "WM_PROJECT_DIR=$WM_PROJECT_DIR but FOAM_SRC=$FOAM_SRC (unset the module first)"
    fi

    mkdir -p "$(dirname "$FOAM_SRC")"
    avail=$(df -Pk "$(dirname "$FOAM_SRC")" | awk 'NR==2 {print $4}')
    if [ "$avail" -lt 6000000 ]; then
        die "need >= 6 GB free next to $FOAM_SRC, have $((avail / 1024)) MB"
    fi

    log "check: ok (free space $((avail / 1024)) MB, $WM_NCOMPPROCS jobs)"
}

stage_clone()
{
    if [ -d "$FOAM_SRC/.git" ]; then
        log "clone: $FOAM_SRC already present"
        return 0
    fi
    git clone --depth 1 --branch "$FOAM_TAG" \
        https://gitlab.com/openfoam/core/openfoam.git "$FOAM_SRC"
    git -C "$FOAM_SRC" rev-parse HEAD > "$FOAM_SRC/.build-commit"
}

# Source the tree's own environment, overriding anything the caller had.
foam_env()
{
    [ -f "$FOAM_SRC/etc/bashrc" ] || die "no $FOAM_SRC/etc/bashrc (run the clone stage)"
    # shellcheck disable=SC1091
    . "$FOAM_SRC/etc/bashrc"
    export WM_PROJECT_DIR="$FOAM_SRC"
    export WM_NCOMPPROCS
    log "env: $WM_PROJECT $WM_PROJECT_VERSION $WM_OPTIONS"
}

stage_wmake()
{
    log "wmake: building the build system"
    ( cd "$FOAM_SRC/wmake" && ./Allwmake ) >>"$LOG" 2>&1
}

# src/ is built whole on purpose. The ordered subset in the plan (§2.1) is what a *distribution* should contain, but the
# compile order must be validated against a real tree before it is trusted:
# wmake does not resolve inter-library dependencies.
stage_src()
{
    foam_env
    local start; start=$(date +%s)
    log "src: building all of src/ (this is the expensive stage)"
    ( cd "$FOAM_SRC/src" && ./Allwmake -j -s -q ) >>"$LOG" 2>&1
    log "src: done in $(( $(date +%s) - start ))s"
}

# Resolve an application name to its directory. Names, not paths: the tree
# moved solvers into the modular layout in v2312 and the paths are not stable
# across releases, but the executable names are.
app_dir()
{
    find "$FOAM_SRC/applications" -type d -name "$1" -print -quit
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
            log "apps: $app -> ${dir#"$FOAM_SRC"/}"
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
    local libdir="$FOAM_SRC/platforms/$WM_OPTIONS/lib"
    local missing=""
    for lib in $EXPECTED_LIBS; do
        [ -f "$libdir/$lib.so" ] || missing="$missing $lib"
    done
    [ -z "$missing" ] || die "libraries not produced:$missing"
    # shellcheck disable=SC2086
    set -- $EXPECTED_LIBS
    log "libs: all $# expected libraries present"
}

stage_plugins()
{
    foam_env
    log "plugins: building this repository against the reduced tree"
    ( cd "$REPO_DIR" && ./Allwmake ) >>"$LOG" 2>&1 || die "plugin build failed (see $LOG)"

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
    version="$FOAM_TAG-$(git -C "$FOAM_SRC" rev-parse --short HEAD)"
    local root="$DIST/$name-$version"
    local prefix="$root/opt/$name"

    log "tarball: staging $root"
    rm -rf "$root"
    mkdir -p "$prefix"/{bin,etc,platforms/"$WM_OPTIONS"/{bin,lib}}

    cp -a "$FOAM_SRC/etc/." "$prefix/etc/"
    cp -a "$FOAM_SRC/bin/." "$prefix/bin/"
    # Only the applications that were actually built, not every leftover binary.
    for app in $APPS; do
        find "$FOAM_SRC/platforms/$WM_OPTIONS/bin" -maxdepth 1 -name "$app" \
            -exec cp -a {} "$prefix/platforms/$WM_OPTIONS/bin/" \;
    done
    # Library closure of those applications plus the plugin dependencies.
    cp -a "$FOAM_SRC/platforms/$WM_OPTIONS/lib/." "$prefix/platforms/$WM_OPTIONS/lib/"

    cp "$FOAM_SRC/LICENSE" "$prefix/LICENSE" 2>/dev/null || true

    cat > "$prefix/NOTICE" <<'EOF'
This distribution is a reduced build of OpenFOAM (GPL-3.0-or-later).
It is NOT OpenFOAM as distributed by OpenCFD Ltd or the OpenFOAM Foundation.
"OpenFOAM" is a registered trade mark; the name is used here descriptively only.
EOF

    {
        echo "tag:        $FOAM_TAG"
        echo "commit:     $(git -C "$FOAM_SRC" rev-parse HEAD)"
        echo "platform:   $WM_OPTIONS"
        echo "compiler:   $(${WM_CXX:-g++} --version | head -1)"
        echo "date:       $(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "app set:"
        for app in $APPS; do echo "  $app"; done
        echo
        echo "Corresponding source: https://gitlab.com/openfoam/core/openfoam at the"
        echo "commit above, plus the patch(es) in this directory, if any."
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
    [ -f "$FOAM_SRC/Allwclean" ] || die "nothing to clean at $FOAM_SRC"
    foam_env
    ( cd "$FOAM_SRC" && ./Allwclean ) >>"$LOG" 2>&1
    log "clean: $FOAM_SRC"
}

# ------------------------------------------------------------------ main ----

case "${1:-all}" in
    --list-apps) for app in $APPS; do echo "$app"; done ;;
    check)   stage_check ;;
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
