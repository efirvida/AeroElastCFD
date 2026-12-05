# SPDX-License-Identifier: GPL-3.0-or-later
# Build image for the CONDA flavour of the release: the toolchain and every
# library come from a conda-forge environment (/opt/conda/envs/build), so the
# resulting binaries link against the same libraries a user gets with
# `conda install` and run inside any conda environment.
FROM almalinux:8

RUN dnf -y install curl tar bzip2 xz git make which diffutils findutils patch file \
 && dnf clean all && rm -rf /var/cache/dnf

# Miniforge (conda-forge only, no licence-gated defaults channel).
RUN curl -fsSL -o /tmp/mf.sh \
      https://github.com/conda-forge/miniforge/releases/latest/download/Miniforge3-Linux-x86_64.sh \
 && bash /tmp/mf.sh -b -p /opt/conda && rm /tmp/mf.sh

# Keep this list in step with conda/requirements.txt (the runtime subset).
COPY conda-build-packages.txt /tmp/pkgs.txt
RUN /opt/conda/bin/conda create -y -n build --override-channels -c conda-forge \
      --file /tmp/pkgs.txt \
 && /opt/conda/bin/conda clean -afy

# Everything runs inside the activated environment (compiler wrappers, CC/CXX,
# PKG_CONFIG_PATH, CMAKE_PREFIX_PATH are set by its activate.d scripts).
SHELL ["/bin/bash", "-c"]
RUN printf '%s\n' '. /opt/conda/etc/profile.d/conda.sh' 'conda activate build' > /etc/profile.d/conda-build.sh \
 && printf '%s\n' '. /etc/profile.d/conda-build.sh' >> /root/.bashrc
ENV BASH_ENV=/etc/profile.d/conda-build.sh \
    BUILD_ROOT=/work/build \
    PLUGINS_DIR=/work/openfoam-fsi-plugins
RUN g++ --version | head -1 && cmake --version | head -1 && mpicc --showme:version | head -1
WORKDIR /work/AeroElastCFD
CMD ["make", "help"]
