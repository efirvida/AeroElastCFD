# SPDX-License-Identifier: GPL-3.0-or-later
# Base image: the toolchain image plus every dependency and OpenFOAM (src/ and
# the apps in apps.list) already built, for one flavour. A release only builds
# the plugins on top (`make package`), minutes instead of hours.
# Build it with scripts/images.sh (context: repo root); its tag is a hash of
# everything that goes into it, so a bump in versions.conf yields a new image.
ARG TOOLCHAIN
FROM ${TOOLCHAIN}
ARG FLAVOUR
ARG PREFER=system
# Same shell as the toolchain image: in the conda one BASH_ENV activates the env.
SHELL ["/bin/bash", "-c"]
ENV FLAVOUR=${FLAVOUR} \
    BUILD_ROOT=/opt/aeroelast/build

COPY . /opt/aeroelast/repo
# One layer: build and prune together, so the object files never reach the image.
RUN cd /opt/aeroelast/repo \
 && { PREFER=${PREFER} make base \
      || { grep -nE 'rror|\*\*\*' "$BUILD_ROOT/build.log" | tail -40; tail -80 "$BUILD_ROOT/build.log"; exit 1; }; } \
 && scripts/base-prune.sh

WORKDIR /work/AeroElastCFD
CMD ["make", "help"]
