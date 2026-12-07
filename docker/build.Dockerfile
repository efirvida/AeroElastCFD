# SPDX-License-Identifier: GPL-3.0-or-later
# Toolchain image for the STANDALONE flavour: AlmaLinux 8 (glibc 2.28) so the
# result runs on any distro at least that recent. Toolchain only: every library
# (Open MPI, scotch, metis, fftw, boost, eigen, libxml2, PETSc, SLEPc, preCICE)
# is built from source on top of it (docker/base.Dockerfile), so nothing here
# ends up in the package. Build it with scripts/images.sh (context: repo root).
ARG ALMALINUX_IMAGE
FROM ${ALMALINUX_IMAGE}
ARG CMAKE_VERSION
ARG CMAKE_SHA256
ARG GCC_TOOLSET

RUN dnf -y install \
      gcc-c++ make git curl tar xz bzip2 which diffutils findutils patch \
      flex bison m4 perl python3 file pkgconf-pkg-config zlib-devel \
      gcc-toolset-${GCC_TOOLSET}-gcc-c++ \
 && dnf clean all && rm -rf /var/cache/dnf \
 && rpm -qa | sort > /opt/toolchain.lock

# CMake from Kitware (the distro's is too old for preCICE), checksum-pinned.
RUN curl -fsSL -o /tmp/cmake.tar.gz \
      "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-x86_64.tar.gz" \
 && echo "${CMAKE_SHA256}  /tmp/cmake.tar.gz" | sha256sum -c - \
 && mkdir -p /opt/cmake && tar -C /opt/cmake --strip-components=1 -xzf /tmp/cmake.tar.gz \
 && ln -s /opt/cmake/bin/* /usr/local/bin/ && rm /tmp/cmake.tar.gz

# gcc-toolset first on PATH for every shell (docker ENV for sh, BASH_ENV for
# the `bash -c` the builds use, which also gets its LD_LIBRARY_PATH etc.).
ENV PATH=/opt/rh/gcc-toolset-${GCC_TOOLSET}/root/usr/bin:${PATH} \
    BASH_ENV=/opt/rh/gcc-toolset-${GCC_TOOLSET}/enable

# Fail the image build, not a multi-hour release run, if the toolchain is wrong.
RUN g++ --version | head -1 && cmake --version | head -1 && flex --version \
 && g++ -dumpfullversion | grep -q "^${GCC_TOOLSET}\."

ENV BUILD_ROOT=/work/build
WORKDIR /work/AeroElastCFD
CMD ["make", "help"]
