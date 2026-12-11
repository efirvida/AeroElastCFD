#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# GPL-3.0 binary distribution: libraries, the applications in apps.list, the
# plugins, the source-built deps, the licence, NOTICE and SOURCE.txt (pinning
# the upstream commit and carrying the plugins' source). The tree is not
# called OpenFOAM (trademark), hence the neutral prefix name.
# A source-built Open MPI is bundled under ext/openmpi (relocated at run time
# through OPAL_PREFIX); env.sh puts everything on the paths from wherever the
# tarball was unpacked. A system MPI is never bundled: it drags its own
# distro-specific dependencies, so only a PREFER=source build is portable.
. "$(dirname "$0")/common.sh"

foam_env
name="aeroelast-cfd"
flavour=""; [ -z "${CONDA_PREFIX:-}" ] || [ "${FLAVOUR:-}" != conda ] || flavour="-conda"
version="$FOAM_TAG-$(git -C "$FOAM_TREE" rev-parse --short HEAD)$flavour"
root="$DIST/$name-$version"
prefix="$root/opt/$name"
platlib="$prefix/platforms/$WM_OPTIONS/lib"

log "package: staging $root"
rm -rf "$root"
mkdir -p "$prefix"/{bin,etc,platforms/"$WM_OPTIONS"/bin} "$platlib"

cp -a "$FOAM_TREE/etc/." "$prefix/etc/"
# etc/bashrc reads the api level from META-INFO/api-info.
cp -a "$FOAM_TREE/META-INFO" "$prefix/META-INFO"
cp -a "$FOAM_TREE/bin/." "$prefix/bin/"
for app in $(app_names); do
    find "$FOAM_TREE/platforms/$WM_OPTIONS/bin" -maxdepth 1 -name "$app" \
        -exec cp -a {} "$prefix/platforms/$WM_OPTIONS/bin/" \;
done
cp -a "$FOAM_TREE/platforms/$WM_OPTIONS/lib/." "$platlib/"

# Source-built deps, flat next to the OpenFOAM libs. System-provided ones are
# not bundled (a release build uses PREFER=source so that everything is).
for d in "$EXT_PREFIX"/scotch/lib "$EXT_PREFIX"/metis/lib "$EXT_PREFIX"/fftw/lib64 \
         "$BOOST_PREFIX"/lib "$LIBXML2_PREFIX"/lib "$PETSC_PREFIX"/lib "$SLEPC_PREFIX"/lib \
         "$PRECICE_PREFIX"/lib; do
    [ -d "$d" ] && cp -a "$d"/lib*.so* "$platlib/"
done
[ -d "$PRECICE_PREFIX/bin" ] && cp -a "$PRECICE_PREFIX/bin/." "$prefix/bin/"
[ -d "$FOAM_USER_LIBBIN" ] || die "no plugin libraries in $FOAM_USER_LIBBIN (run plugins.sh)"
cp -a "$FOAM_USER_LIBBIN/." "$platlib/"

# Open MPI, whole tree (mpirun needs its share/ and lib/openmpi plugins).
if [ "$MPI_MODE" = source ]; then
    mkdir -p "$prefix/ext"
    cp -a "$EXT_PREFIX/openmpi" "$prefix/ext/openmpi"
elif [ -n "$flavour" ]; then
    # conda flavour: MPI and the other libraries come from the user's
    # environment (see conda-requirements.txt), not from the tarball.
    "$SCRIPTS_DIR/render.sh" "$SCRIPTS_DIR/../conda/runtime-requirements.txt" > "$prefix/conda-requirements.txt" \
        || die "package: cannot render conda/runtime-requirements.txt"
else
    log "package: WARNING MPI is the system one ($MPI_BIN): not bundled, tarball is NOT portable"
fi

cat > "$prefix/env.sh" <<ENVSH
# Source this file: . /path/to/aeroelast-cfd/env.sh
# Everything is resolved from the location of this file, so the tree can be
# unpacked anywhere. Needs only a C++ runtime and zlib from the system.
_aero_src="\${BASH_SOURCE[0]:-\$0}"   # bash, or zsh when sourced
_aero_root=\$(cd "\${_aero_src%/*}" && pwd -L)
unset _aero_src
if [ -d "\$_aero_root/ext/openmpi" ]; then
    export OPAL_PREFIX="\$_aero_root/ext/openmpi"
    export PATH="\$OPAL_PREFIX/bin:\$PATH"
    export LD_LIBRARY_PATH="\$OPAL_PREFIX/lib:\${LD_LIBRARY_PATH:-}"
    # Open MPI 4 refuses to start, even on a single node, when neither ssh nor
    # rsh exists (bare containers). An empty agent lets local runs work; a value
    # set by the user is left alone.
    [ -n "\${OMPI_MCA_plm_rsh_agent+x}" ] || command -v ssh >/dev/null 2>&1 \\
        || command -v rsh >/dev/null 2>&1 || export OMPI_MCA_plm_rsh_agent=
fi
export PATH="\$_aero_root/bin:\$PATH"
# conda flavour: libraries live in the environment this tree is activated from.
if [ -n "\${CONDA_PREFIX:-}" ] && [ -f "\$_aero_root/conda-requirements.txt" ]; then
    export LD_LIBRARY_PATH="\$CONDA_PREFIX/lib:\${LD_LIBRARY_PATH:-}"
fi
# etc/bashrc returns non-zero on normal paths; do not abort a strict-mode caller.
. "\$_aero_root/etc/bashrc" WM_LABEL_SIZE=$FOAM_LABEL_SIZE || :
export LD_LIBRARY_PATH="\$FOAM_LIBBIN:\$FOAM_LIBBIN/\$FOAM_MPI:\${LD_LIBRARY_PATH:-}"
unset _aero_root
ENVSH

# The licence file name varies by release (COPYING, LICENSE.md).
lic=""
for f in COPYING LICENSE.md LICENSE; do
    [ -f "$FOAM_TREE/$f" ] && { lic="$f"; break; }
done
[ -n "$lic" ] || die "no licence file in $FOAM_TREE"
cp "$FOAM_TREE/$lic" "$prefix/$lic"

# GPL corresponding source for what is not upstream: the plugins, at the exact
# commit that was built, without build products.
plugins_rev="unversioned"
if git -C "$PLUGINS_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    plugins_rev=$(git -C "$PLUGINS_DIR" rev-parse HEAD)
    git -C "$PLUGINS_DIR" diff --quiet HEAD -- \
        || log "package: WARNING plugins repo has uncommitted changes; the source archive is HEAD, not the build"
    git -C "$PLUGINS_DIR" archive --format=tar --prefix=openfoam-fsi-plugins/ HEAD \
        | xz > "$root/openfoam-fsi-plugins-src.tar.xz"
else
    tar -C "$(dirname "$PLUGINS_DIR")" --exclude=.git --exclude=platforms \
        -cJf "$root/openfoam-fsi-plugins-src.tar.xz" "$(basename "$PLUGINS_DIR")"
fi

cat > "$prefix/NOTICE" <<'NOTE'
This distribution is a reduced build of OpenFOAM (GPL-3.0-or-later).
It is NOT OpenFOAM as distributed by OpenCFD Ltd or the OpenFOAM Foundation.
"OpenFOAM" is a registered trade mark; the name is used here descriptively only.
Bundled third-party libraries built from source: SCOTCH and PT-SCOTCH
(CeCILL-C, 64-bit integers), METIS 5.1.0 (Apache-2.0, 64-bit integers),
FFTW 3.3.10 (GPL-2.0-or-later), Boost (Boost Software License),
libxml2 (MIT), PETSc (BSD-2-Clause), SLEPc (BSD-2-Clause), preCICE (MIT), Open MPI
(BSD-3-Clause, under ext/openmpi when built from source).
NOTE

{
    echo "tag:        $FOAM_TAG"
    echo "commit:     $(git -C "$FOAM_TREE" rev-parse HEAD)"
    echo "platform:   $WM_OPTIONS"
    echo "plugins:    $plugins_rev (openfoam-fsi-plugins-src.tar.xz)"
    echo "compiler:   $(${WM_CXX:-g++} --version | head -1)"
    echo "date:       $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "app set:"
        for app in $(app_names); do echo "  $app"; done
    echo
    echo "Corresponding source: $FOAM_URL at the commit above, plus"
    echo "openfoam-fsi-plugins-src.tar.xz and the patch(es) next to this tarball."
} > "$prefix/SOURCE.txt"

[ ! -d "$DIST/patches" ] || cp -a "$DIST/patches" "$root/patches"

log "package: compressing"
tar -C "$DIST" -cJf "$DIST/$name-$version.tar.xz" "$(basename "$root")"
log "package: $DIST/$name-$version.tar.xz ($(du -h "$DIST/$name-$version.tar.xz" | cut -f1))"
