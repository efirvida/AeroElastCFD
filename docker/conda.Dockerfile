# SPDX-License-Identifier: GPL-3.0-or-later
# Toolchain image for the CONDA flavour: the toolchain and every library come
# from a conda-forge environment (/opt/conda/envs/build), so the resulting
# binaries link against the same libraries a user gets with `conda install` and
# run inside any conda environment. Library versions come from versions.conf
# (rendered into conda-build-packages.txt). Build it with scripts/images.sh
# (context: repo root).
ARG ALMALINUX_IMAGE
FROM ${ALMALINUX_IMAGE}
ARG MINIFORGE_VERSION

RUN dnf -y install curl tar bzip2 xz git make which diffutils findutils patch file \
 && dnf clean all && rm -rf /var/cache/dnf

# Miniforge (conda-forge only, no licence-gated defaults channel), pinned.
RUN curl -fsSL -o /tmp/mf.sh \
      "https://github.com/conda-forge/miniforge/releases/download/${MINIFORGE_VERSION}/Miniforge3-${MINIFORGE_VERSION}-Linux-x86_64.sh" \
 && bash /tmp/mf.sh -b -p /opt/conda && rm /tmp/mf.sh

COPY versions.conf /tmp/pins/versions.conf
COPY scripts/render.sh /tmp/pins/scripts/render.sh
COPY docker/conda-build-packages.txt /tmp/pins/pkgs.in
RUN /tmp/pins/scripts/render.sh /tmp/pins/pkgs.in > /tmp/pins/pkgs.txt \
 && /opt/conda/bin/conda create -y -n build --override-channels -c conda-forge \
      --file /tmp/pins/pkgs.txt \
 && /opt/conda/bin/conda list -n build --explicit > /opt/toolchain.lock \
 && /opt/conda/bin/conda clean -afy && rm -rf /tmp/pins

# Everything runs inside the activated environment (compiler wrappers, CC/CXX,
# PKG_CONFIG_PATH, CMAKE_PREFIX_PATH are set by its activate.d scripts).
SHELL ["/bin/bash", "-c"]
RUN printf '%s\n' '. /opt/conda/etc/profile.d/conda.sh' 'conda activate build' > /etc/profile.d/conda-build.sh \
 && printf '%s\n' '. /etc/profile.d/conda-build.sh' >> /root/.bashrc
ENV BASH_ENV=/etc/profile.d/conda-build.sh \
    BUILD_ROOT=/work/build
RUN g++ --version | head -1 && cmake --version | head -1 && mpicc --showme:version | head -1
WORKDIR /work/AeroElastCFD
CMD ["make", "help"]
