#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Portability matrix: runs `make check configure` inside distro containers.
#   tools/test-matrix.sh [-r docker|podman] [-m bare|full] [distro...]
# bare = toolchain only (every dependency must resolve to "source");
# full = toolchain + the distro's -dev libraries (detectors must accept or
# reject them for the right reason). Default: all distros, both modes.
# The repo and the plugins checkout are mounted read-only; builds go to /tmp.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
plugins=$(cd "$here/../openfoam-fsi-plugins" && pwd) || { echo "plugins repo not found" >&2; exit 2; }
rt=docker; modes="bare full"
while getopts r:m: o; do
    case $o in r) rt=$OPTARG ;; m) modes=$OPTARG ;; *) exit 2 ;; esac
done
shift $((OPTIND - 1))

# name|image|package manager|toolchain packages|extra packages for "full"
matrix=(
"ubuntu24|ubuntu:24.04|apt|build-essential flex bison cmake git curl xz-utils pkg-config zlib1g-dev|libboost-all-dev libeigen3-dev libxml2-dev libpetsc-real-dev openmpi-bin libopenmpi-dev libscotch-dev libptscotch-dev libmetis-dev libfftw3-dev"
"debian12|debian:12|apt|build-essential flex bison cmake git curl xz-utils pkg-config zlib1g-dev|libboost-all-dev libeigen3-dev libxml2-dev libpetsc-real-dev openmpi-bin libopenmpi-dev libscotch-dev libptscotch-dev libmetis-dev libfftw3-dev"
"alma8|almalinux:8|dnf|gcc-c++ flex bison cmake make git curl tar xz pkgconf-pkg-config zlib-devel diffutils findutils|boost-devel libxml2-devel openmpi openmpi-devel fftw-devel"
"alma9|almalinux:9|dnf|gcc-c++ flex bison cmake make git curl-minimal tar xz pkgconf-pkg-config zlib-devel diffutils findutils|boost-devel eigen3-devel libxml2-devel openmpi openmpi-devel fftw-devel"
"arch|archlinux:latest|pacman|base-devel flex bison cmake git curl xz pkgconf zlib|boost eigen libxml2 petsc openmpi scotch metis fftw"
"opensuse|opensuse/tumbleweed|zypper|gcc-c++ flex bison cmake make git curl tar xz pkg-config zlib-devel diffutils findutils|boost-devel eigen3-devel libxml2-devel openmpi4-devel fftw3-devel"
)

install_cmd()  # install_cmd <pm> <packages>
{
    case "$1" in
        apt)    echo "apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $2" ;;
        dnf)    echo "dnf -y -q install $2" ;;
        pacman) echo "pacman -Syu --noconfirm --needed $2" ;;
        zypper) echo "zypper -q -n --gpg-auto-import-keys install --no-recommends $2" ;;
    esac
}

sel=("$@")
fail=0
for row in "${matrix[@]}"; do
    IFS='|' read -r name image pm base extra <<<"$row"
    [ ${#sel[@]} -eq 0 ] || [[ " ${sel[*]} " == *" $name "* ]] || continue
    for mode in $modes; do
        cmd="set -e; $(install_cmd "$pm" "$base")"
        # Extra packages are required to exist: a missing one fails the run
        # instead of silently turning "full" into "bare".
        [ "$mode" != full ] || cmd="$cmd; $(install_cmd "$pm" "$extra")"
        cmd="$cmd; cd /repo && BUILD_ROOT=/tmp/build PLUGINS_DIR=/plugins make check configure >/dev/null && grep 'configure:' /tmp/build/build.log"
        out=$("$rt" run --rm -v "$here":/repo:ro -v "$plugins":/plugins:ro "$image" bash -c "$cmd" 2>&1)
        rc=$?
        if [ $rc -eq 0 ]; then echo "PASS $name/$mode"; else echo "FAIL $name/$mode (rc=$rc)"; fail=1; fi
        echo "$out" | grep -E 'configure:|ERROR|rror:|E: |not found|No match|Unable' | tail -12 | sed 's/^/    /'
    done
done
exit $fail
