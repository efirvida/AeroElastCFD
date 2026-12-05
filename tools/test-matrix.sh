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

# name|image|refresh+install-toolchain|extra packages for "full"
matrix=(
"ubuntu24|ubuntu:24.04|apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq build-essential flex bison cmake git curl xz-utils pkg-config zlib1g-dev|libboost-all-dev libeigen3-dev libxml2-dev libpetsc-dev openmpi-bin libopenmpi-dev libscotch-dev libptscotch-dev libmetis-dev libfftw3-dev"
"debian12|debian:12|apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq build-essential flex bison cmake git curl xz-utils pkg-config zlib1g-dev|libboost-all-dev libeigen3-dev libxml2-dev libpetsc-dev openmpi-bin libopenmpi-dev libscotch-dev libptscotch-dev libmetis-dev libfftw3-dev"
"alma8|almalinux:8|dnf -y -q install gcc-c++ flex bison cmake make git curl tar xz pkgconf-pkg-config zlib-devel diffutils findutils|boost-devel libxml2-devel openmpi openmpi-devel fftw-devel"
"alma9|almalinux:9|dnf -y -q install gcc-c++ flex bison cmake make git curl-minimal tar xz pkgconf-pkg-config zlib-devel diffutils findutils|boost-devel eigen3-devel libxml2-devel openmpi openmpi-devel fftw-devel"
"arch|archlinux:latest|pacman -Syu --noconfirm --needed base-devel flex bison cmake git curl xz pkgconf zlib|boost eigen libxml2 petsc openmpi scotch metis fftw"
"opensuse|opensuse/leap:15.6|zypper -q -n install gcc-c++ flex bison cmake make git curl tar xz pkg-config zlib-devel diffutils findutils|boost-devel eigen3-devel libxml2-devel openmpi4-devel fftw3-devel"
)

sel=("$@")
fail=0
for row in "${matrix[@]}"; do
    IFS='|' read -r name image base extra <<<"$row"
    [ ${#sel[@]} -eq 0 ] || [[ " ${sel[*]} " == *" $name "* ]] || continue
    for mode in $modes; do
        cmd="set -e; $base"
        [ "$mode" != full ] || cmd="$cmd && { case \"$base\" in dnf*) dnf -y -q install $extra;; apt*) DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $extra;; pacman*) pacman -S --noconfirm --needed $extra;; zypper*) zypper -q -n install $extra;; esac; } || echo 'WARN: some optional packages missing'"
        cmd="$cmd; cd /repo && BUILD_ROOT=/tmp/build PLUGINS_DIR=/plugins make check configure && grep 'configure:' /tmp/build/build.log"
        out=$("$rt" run --rm -v "$here":/repo:ro -v "$plugins":/plugins:ro "$image" bash -c "$cmd" 2>&1)
        rc=$?
        if [ $rc -eq 0 ]; then echo "PASS $name/$mode"; else echo "FAIL $name/$mode (rc=$rc)"; fail=1; fi
        echo "$out" | grep -E 'configure:|error|Error|FAIL|need|not found|WARN' | tail -15 | sed 's/^/    /'
    done
done
exit $fail
