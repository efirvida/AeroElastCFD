#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Install an aeroelast-cfd release into the ACTIVE conda environment. Activating
# the environment then loads the solver environment; deactivating unloads it.
#
#   conda activate myenv
#   bash install.sh                       # latest GitHub release
#   bash install.sh path/to/tarball.tar.xz
#   bash install.sh v1.0.0
#
# The tarball carries its own Open MPI and libraries, so nothing else has to be
# installed in the environment. Do not also load conda's openmpi in the same
# environment: the bundled one is put first on PATH and must not be mixed.
set -eu
repo=efirvida/AeroElastCFD
[ -n "${CONDA_PREFIX:-}" ] || { echo "no active conda environment (conda activate <env> first)" >&2; exit 1; }
[ "$CONDA_DEFAULT_ENV" != base ] || echo "warning: installing into the base environment" >&2

# Default: the conda flavour (links against conda-forge libraries). Use
# FLAVOUR=standalone for the tarball that bundles its own Open MPI.
case "${FLAVOUR:-conda}" in
    conda) FLAVOUR_SUFFIX="-conda" ;;
    standalone) FLAVOUR_SUFFIX="" ;;
    *) echo "FLAVOUR must be conda or standalone" >&2; exit 1 ;;
esac
arg="${1:-latest}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
if [ -f "$arg" ]; then
    tarball="$arg"
else
    if [ "$arg" = latest ]; then url="https://github.com/$repo/releases/latest/download"
    else url="https://github.com/$repo/releases/download/$arg"; fi
    api="https://api.github.com/repos/$repo/releases/${arg/#v/tags/v}"
    [ "$arg" != latest ] || api="https://api.github.com/repos/$repo/releases/latest"
    names=$(curl -fsSL "$api" | grep -o '"name": *"aeroelast-cfd-[^"]*\.tar\.xz"' | sed 's/.*"\(aeroelast-cfd-[^"]*\)"/\1/')
    if [ -n "$FLAVOUR_SUFFIX" ]; then name=$(printf '%s\n' "$names" | grep -- '-conda\.tar\.xz$' | head -1)
    else name=$(printf '%s\n' "$names" | grep -v -- '-conda\.tar\.xz$' | head -1); fi
    [ -n "$name" ] || { echo "no tarball found in release '$arg'" >&2; exit 1; }
    echo "downloading $name"
    curl -fL "$url/$name" -o "$tmp/pkg.tar.xz"
    if curl -fsSL "$url/SHA256SUMS" -o "$tmp/SHA256SUMS" 2>/dev/null; then
        want=$(grep " $name\$" "$tmp/SHA256SUMS" | cut -d' ' -f1)
        got=$(sha256sum "$tmp/pkg.tar.xz" | cut -d' ' -f1)
        [ "$want" = "$got" ] || { echo "checksum mismatch" >&2; exit 1; }
    fi
    tarball="$tmp/pkg.tar.xz"
fi

dest="$CONDA_PREFIX/opt/aeroelast-cfd"
rm -rf "$dest"; mkdir -p "$CONDA_PREFIX/opt" "$tmp/x"
tar -C "$tmp/x" -xJf "$tarball"
mv "$tmp"/x/*/opt/aeroelast-cfd "$dest"
[ -f "$dest/env.sh" ] || { echo "not an aeroelast-cfd release (no env.sh)" >&2; exit 1; }

# The conda flavour links against the environment's own libraries.
if [ -f "$dest/conda-requirements.txt" ]; then
    echo "installing runtime packages from conda-forge"
    conda install -y --override-channels -c conda-forge --file "$dest/conda-requirements.txt"
fi

mkdir -p "$CONDA_PREFIX/etc/conda/activate.d" "$CONDA_PREFIX/etc/conda/deactivate.d"
cat > "$CONDA_PREFIX/etc/conda/activate.d/aeroelast-cfd.sh" <<'ACT'
_aero_root="$CONDA_PREFIX/opt/aeroelast-cfd"
export _AERO_OLD_PATH="$PATH"
export _AERO_OLD_LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-}"
# env.sh uses BASH_SOURCE and `etc/bashrc` returns non-zero on normal paths.
. "$_aero_root/env.sh" || :
unset _aero_root
ACT
cat > "$CONDA_PREFIX/etc/conda/deactivate.d/aeroelast-cfd.sh" <<'DEACT'
# Only undo what activate.d did (the env may have been activated before install).
if [ -n "${_AERO_OLD_PATH:-}" ]; then
    for v in $(printenv | cut -d= -f1 | grep -E '^(WM|FOAM)_|^OPAL_PREFIX$'); do unset "$v"; done
    export PATH="$_AERO_OLD_PATH"
    if [ -n "${_AERO_OLD_LD_LIBRARY_PATH:-}" ]; then export LD_LIBRARY_PATH="$_AERO_OLD_LD_LIBRARY_PATH"; else unset LD_LIBRARY_PATH; fi
    unset _AERO_OLD_PATH _AERO_OLD_LD_LIBRARY_PATH
fi
DEACT

echo "installed in $dest"
echo "re-activate to load it:  conda deactivate && conda activate $CONDA_DEFAULT_ENV"
