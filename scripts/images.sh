#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Docker images of the build, one chain per flavour:
#   toolchain  $NS/aeroelast-cfd-build:<alma8|conda>-<hash>      compilers (+ conda libs)
#   base       $NS/aeroelast-cfd-base:<foam>-<flavour>-<hash>    + deps + OpenFOAM built
# The hash covers everything that goes into the image (the effective values of
# versions.conf except PLUGINS_*, the Dockerfiles, the build scripts, apps.list),
# so bumping e.g. PETSC_VERSION or FOAM_TAG gives a new tag and a stale image is
# never reused. Moving tags (<alma8|conda>, <foam>-<flavour>) point at the
# latest build; every version is also a label (docker inspect).
#
#   scripts/images.sh <standalone|conda> tags              print the tags (KEY=VALUE)
#   scripts/images.sh <standalone|conda> toolchain [--push] build unless it exists
#   scripts/images.sh <standalone|conda> base [--push]      build unless it exists
#   FORCE=1 rebuilds even if the tag exists. NS (default efirvida) is the namespace.
set -euo pipefail
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_DIR"

flavour="${1:?usage: images.sh <standalone|conda> <tags|toolchain|base> [--push]}"
action="${2:?usage: images.sh <standalone|conda> <tags|toolchain|base> [--push]}"
push=""; [ "${3:-}" != --push ] || push=1
NS="${NS:-efirvida}"

case "$flavour" in
    standalone) tc=alma8; dockerfile=docker/build.Dockerfile; prefer=source ;;
    conda)      tc=conda; dockerfile=docker/conda.Dockerfile; prefer=system ;;
    *) echo "images.sh: unknown flavour '$flavour'" >&2; exit 2 ;;
esac

# Effective versions.conf (environment wins, as in common.sh), PLUGINS_* left
# out: the plugins are built on top of the image, they must not invalidate it.
versions()
{
    local k v
    while IFS='=' read -r k v; do
        case "$k" in ''|'#'*|PLUGINS_*) continue ;; esac
        printf '%s=%s\n' "$k" "${!k:-$v}"
    done < versions.conf
}
val() { versions | sed -n "s/^$1=//p"; }

hash_of()  # stdin -> 12 hex chars
{
    sha256sum | cut -c1-12
}

tc_inputs()
{
    cat "$dockerfile"
    val ALMALINUX_IMAGE
    [ "$flavour" != standalone ] || { val CMAKE_VERSION; val CMAKE_SHA256; val GCC_TOOLSET; }
    if [ "$flavour" = conda ]; then
        val MINIFORGE_VERSION
        scripts/render.sh docker/conda-build-packages.txt
    fi
}
toolchain_tag="$NS/aeroelast-cfd-build:$tc-$(tc_inputs | hash_of)"
toolchain_latest="$NS/aeroelast-cfd-build:$tc"

base_inputs()
{
    echo "$toolchain_tag"
    versions
    cat docker/base.Dockerfile Makefile scripts/apps.list
    # Every script that runs during `make base` (not plugins/verify/package).
    cat scripts/common.sh scripts/check.sh scripts/configure.sh scripts/render.sh \
        scripts/dep-*.sh scripts/deps-site.sh scripts/openfoam-*.sh scripts/base-prune.sh
}
foam=$(val FOAM_TAG); foam=${foam#OpenFOAM-}
base_tag="$NS/aeroelast-cfd-base:$foam-$flavour-$(base_inputs | hash_of)"
base_latest="$NS/aeroelast-cfd-base:$foam-$flavour"

exists()  # local or in the registry
{
    docker image inspect "$1" >/dev/null 2>&1 || docker manifest inspect "$1" >/dev/null 2>&1
}

labels()
{
    local kv
    printf -- '--label\norg.opencontainers.image.source=https://github.com/efirvida/AeroElastCFD\n'
    printf -- '--label\norg.opencontainers.image.revision=%s\n' "$(git rev-parse HEAD 2>/dev/null || echo unknown)"
    while IFS= read -r kv; do printf -- '--label\naeroelast.%s\n' "$kv"; done < <(versions)
}

build()  # <tag> <moving tag> <dockerfile> [build args...]
{
    local tag="$1" latest="$2" file="$3"; shift 3
    if [ -z "${FORCE:-}" ] && exists "$tag"; then
        echo "images.sh: $tag already exists, not rebuilding"
        return 0
    fi
    local -a lab
    mapfile -t lab < <(labels)
    docker build -f "$file" "$@" "${lab[@]}" -t "$tag" -t "$latest" .
    if [ -n "$push" ]; then docker push "$tag"; docker push "$latest"; fi
}

case "$action" in
    tags)
        echo "TOOLCHAIN_IMAGE=$toolchain_tag"
        echo "TOOLCHAIN_LATEST=$toolchain_latest"
        echo "BASE_IMAGE=$base_tag"
        echo "BASE_LATEST=$base_latest"
        ;;
    toolchain)
        build "$toolchain_tag" "$toolchain_latest" "$dockerfile" \
            --build-arg "ALMALINUX_IMAGE=$(val ALMALINUX_IMAGE)" \
            --build-arg "MINIFORGE_VERSION=$(val MINIFORGE_VERSION)" \
            --build-arg "CMAKE_VERSION=$(val CMAKE_VERSION)" \
            --build-arg "CMAKE_SHA256=$(val CMAKE_SHA256)" \
            --build-arg "GCC_TOOLSET=$(val GCC_TOOLSET)"
        ;;
    base)
        exists "$toolchain_tag" || { echo "images.sh: build $toolchain_tag first (toolchain)" >&2; exit 1; }
        build "$base_tag" "$base_latest" docker/base.Dockerfile \
            --build-arg "TOOLCHAIN=$toolchain_tag" \
            --build-arg "FLAVOUR=$flavour" \
            --build-arg "PREFER=$prefer"
        ;;
    *) echo "images.sh: unknown action '$action'" >&2; exit 2 ;;
esac
