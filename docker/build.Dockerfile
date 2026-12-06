# SPDX-License-Identifier: GPL-3.0-or-later
# Toolchain image for the STANDALONE flavour: AlmaLinux 8 (glibc 2.28) so the
# result runs on any distro at least that recent. Toolchain only: every library
# (Open MPI, scotch, metis, fftw, boost, eigen, libxml2, PETSc, SLEPc, preCICE)
# is built from source on top of it (docker/base.Dockerfile), so nothing here
# ends up in the package. Build it with scripts/images.sh (context: repo root).
ARG ALMALINUX_IMAGE
FROM ${ALMALINUX_IMAGE}

RUN dnf -y install \
      gcc-c++ make cmake git curl tar xz bzip2 which diffutils findutils patch \
      flex bison m4 perl python3 file pkgconf-pkg-config zlib-devel \
 && dnf clean all && rm -rf /var/cache/dnf \
 && rpm -qa | sort > /opt/toolchain.lock

# Fail the image build, not a multi-hour release run, if the toolchain is wrong.
RUN g++ --version | head -1 && cmake --version | head -1 && flex --version

ENV BUILD_ROOT=/work/build
WORKDIR /work/AeroElastCFD
CMD ["make", "help"]
