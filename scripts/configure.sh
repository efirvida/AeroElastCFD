#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Decide per dependency: system copy or build from source. Checks what the
# build needs (64-bit integers), not just presence. Writes build.conf.
#   PREFER=source           everything from source (releases)
#   WITH_<DEP>=system|source  override one
. "$(dirname "$0")/common.sh"

SYS_INC="/usr/include /usr/local/include /usr/include/scotch /usr/include/openmpi-x86_64 /usr/include/openmpi-x86_64/scotch /usr/include/x86_64-linux-gnu /usr/include/x86_64-linux-gnu/openmpi"
SYS_LIB="/usr/lib64 /usr/lib /usr/local/lib /usr/lib/x86_64-linux-gnu /usr/lib64/openmpi/lib"

find_header()  # <name> -> first path
{
    local d
    for d in $SYS_INC; do [ -f "$d/$1" ] && { printf '%s\n' "$d/$1"; return 0; }; done
    return 1
}

find_lib()  # <name without lib/.so>
{
    local d f
    for d in $SYS_LIB; do
        for f in "$d"/lib"$1".so "$d"/lib"$1".so.*; do [ -e "$f" ] && return 0; done
    done
    return 1
}

detect_scotch()
{
    local h
    h=$(find_header scotch.h) || { echo "source: no scotch.h"; return; }
    grep -Eq 'typedef +(int64_t|long) +SCOTCH_Num' "$h" \
        || { echo "source: $h has 32-bit SCOTCH_Num (need 64)"; return; }
    find_header ptscotch.h >/dev/null || { echo "source: no ptscotch.h"; return; }
    if ! find_lib scotch || ! find_lib ptscotch; then
        echo "source: no libscotch/libptscotch"; return
    fi
    echo system
}

detect_metis()
{
    local h
    h=$(find_header metis.h) || { echo "source: no metis.h (a metis64.h package is not found by OpenFOAM)"; return; }
    grep -Eq '^#define +IDXTYPEWIDTH +64' "$h" \
        || { echo "source: $h has 32-bit idx_t (need 64)"; return; }
    find_lib metis || { echo "source: no libmetis"; return; }
    echo system
}

detect_fftw()
{
    find_header fftw3.h >/dev/null || { echo "source: no fftw3.h"; return; }
    find_lib fftw3 || { echo "source: no libfftw3"; return; }
    echo system
}

# preCICE 3.5 requires Boost >= 1.83 and finds it in CONFIG mode, so the CMake
# package (installed by `b2 install`) is required, not just the headers.
detect_boost()
{
    local base cfg dir v major minor
    for base in ${CONDA_PREFIX:+"$CONDA_PREFIX/lib"} "/usr/lib/$(uname -m)-linux-gnu" /usr/lib /usr/lib64 /usr/local/lib /usr/local/lib64 /usr/share; do
        for cfg in "$base"/cmake/Boost-*/BoostConfig.cmake; do
            [ -f "$cfg" ] || continue
            dir=$(dirname "$cfg")
            v=${dir##*/Boost-}
            major=${v%%.*}
            minor=${v#*.}; minor=${minor%%.*}
            case "$major$minor" in ''|*[!0-9]*) continue ;; esac
            if [ "$major" -gt 1 ] || { [ "$major" -eq 1 ] && [ "$minor" -ge 83 ]; }; then
                echo system
                return
            fi
        done
    done
    echo "source: Boost >= 1.83 CMake config not found"
}

detect_eigen()
{
    local pc v major minor
    command -v pkg-config >/dev/null 2>&1 || { echo "source: no pkg-config"; return; }
    pkg-config --exists eigen3 || { echo "source: Eigen3 pkg-config file not found"; return; }
    pc=$(pkg-config --variable=pcfiledir eigen3)
    case "$pc" in "$EIGEN_PREFIX"/*) echo "source: only the in-tree Eigen3 is visible"; return ;; esac
    v=$(pkg-config --modversion eigen3)
    major=${v%%.*}
    minor=${v#*.}; minor=${minor%%.*}
    case "$major$minor" in ''|*[!0-9]*) echo "source: cannot parse Eigen3 version '$v'"; return ;; esac
    if [ "$major" -lt 3 ] || { [ "$major" -eq 3 ] && [ "$minor" -lt 4 ]; }; then
        echo "source: Eigen3 $v is older than 3.4"
        return
    fi
    echo system
}

detect_libxml2()
{
    local pc
    command -v pkg-config >/dev/null 2>&1 || { echo "source: no pkg-config"; return; }
    pkg-config --exists libxml-2.0 || { echo "source: libxml-2.0 pkg-config file not found"; return; }
    pc=$(pkg-config --variable=pcfiledir libxml-2.0)
    case "$pc" in "$LIBXML2_PREFIX"/*) echo "source: only the in-tree libxml2 is visible"; return ;; esac
    echo system
}

# PETSc is needed by preCICE for the global-iterative RBF mappings. Reusing a
# system PETSc is only safe when MPI also comes from the system; a source MPI
# must be matched by a source PETSc.
detect_petsc()
{
    local pc v major minor
    [ "$MPI_MODE" = system ] \
        || { echo "source: MPI is from source, PETSc must match it"; return; }
    command -v pkg-config >/dev/null 2>&1 || { echo "source: no pkg-config"; return; }
    pkg-config --exists PETSc || { echo "source: PETSc.pc not found"; return; }
    pc=$(pkg-config --variable=pcfiledir PETSc)
    case "$pc" in "$PETSC_PREFIX"/*) echo "source: only the in-tree PETSc is visible"; return ;; esac
    v=$(pkg-config --modversion PETSc)
    major=${v%%.*}
    minor=${v#*.}; minor=${minor%%.*}
    case "$major$minor" in ''|*[!0-9]*) echo "source: cannot parse PETSc version '$v'"; return ;; esac
    if [ "$major" -lt 3 ] || { [ "$major" -eq 3 ] && [ "$minor" -lt 19 ]; }; then
        echo "source: PETSc $v is older than 3.19"
        return
    fi
    echo system
}

# SLEPc must be built against the very PETSc in use, so a system copy only
# counts when PETSc is also the system one and the major.minor match.
detect_slepc()
{
    local v pv
    [ "$(detect_petsc)" = system ] \
        || { echo "source: PETSc is from source, SLEPc must match it"; return; }
    pkg-config --exists slepc || { echo "source: slepc.pc not found"; return; }
    v=$(pkg-config --modversion slepc)
    pv=$(pkg-config --modversion PETSc)
    [ "$(printf '%s' "$v" | cut -d. -f1-2)" = "$(printf '%s' "$pv" | cut -d. -f1-2)" ] \
        || { echo "source: SLEPc $v does not match PETSc $pv"; return; }
    echo system
}

# preCICE is only needed by the OpenFOAM adapter plugin, but its major version
# must match the adapter API (v3).
detect_precice()
{
    local pc libdir v major minor
    command -v pkg-config >/dev/null 2>&1 || { echo "source: no pkg-config"; return; }
    pkg-config --exists libprecice || { echo "source: libprecice.pc not found"; return; }
    pc=$(pkg-config --variable=pcfiledir libprecice)
    case "$pc" in "$PRECICE_PREFIX"/*) echo "source: only the in-tree preCICE is visible"; return ;; esac
    v=$(pkg-config --modversion libprecice)
    major=${v%%.*}
    minor=${v#*.}; minor=${minor%%.*}
    case "$major$minor" in ''|*[!0-9]*) echo "source: cannot parse preCICE version '$v'"; return ;; esac
    if [ "$major" -ne 3 ] || [ "$minor" -lt 5 ]; then
        echo "source: preCICE $v is not 3.5.x (adapter pin)"
        return
    fi
    # The default build enables PETSc mappings; a system preCICE built without
    # it would silently lose rbf-global-iterative, so prefer the local build.
    if [ "${PRECICE_PETSC:-ON}" != OFF ]; then
        libdir=$(pkg-config --variable=libdir libprecice)
        if [ -e "$libdir/libprecice.so" ] && ! ldd "$libdir/libprecice.so" 2>/dev/null | grep -q 'libpetsc'; then
            echo "source: system preCICE was built without PETSc"
            return
        fi
    fi
    echo system
}

MPI_DIRS="/usr/lib64/openmpi/bin /usr/lib/x86_64-linux-gnu/openmpi/bin /usr/lib64/mpi/gcc/openmpi4/bin /usr/lib64/mpi/gcc/openmpi5/bin /opt/openmpi/bin /usr/local/bin"

# Prints "system:<bindir>" or "source: <reason>". Only Open MPI >= 4 counts: the
# plan and the SDumont validation are Open MPI, and `--showme:version` exists
# only there (an MPICH mpicc on PATH is skipped, not mistaken for it).
detect_mpi()
{
    local c d bindir ver
    for d in "" $MPI_DIRS; do
        if [ -z "$d" ]; then c=$(command -v mpicc || true); else c="$d/mpicc"; fi
        [ -n "$c" ] && [ -x "$c" ] || continue
        bindir=$(dirname "$c")
        [ -x "$bindir/mpirun" ] || continue
        ver=$("$c" --showme:version 2>/dev/null | sed -n 's/.*Open MPI \([0-9][0-9]*\)\..*/\1/p')
        [ -n "$ver" ] && [ "$ver" -ge 4 ] || continue
        echo "system:$bindir"; return
    done
    echo "source: no usable Open MPI >= 4 (mpicc + mpirun) found"
}

prefer="${PREFER:-system}"
log "configure: PREFER=$prefer"
{
    echo "# Written by scripts/configure.sh on $(date -u +%Y-%m-%dT%H:%M:%SZ)."
    echo "# Edit freely or override with WITH_<DEP>=system|source."
} > "$CONF"
res=$(detect_mpi)
[ "$prefer" != source ] || res="source: PREFER=source"
MPI_MODE=${res%%:*}
log "configure: mpi -> $res"
printf 'MPI_MODE=%s\n' "$MPI_MODE" >> "$CONF"
case "$res" in system:*) MPI_BIN=${res#system:}; printf 'MPI_BIN=%s\n' "$MPI_BIN" >> "$CONF" ;; esac
for d in scotch metis fftw boost eigen libxml2 petsc slepc precice; do
    res=$("detect_$d")
    [ "$prefer" != source ] || res="source: PREFER=source"
    log "configure: $d -> $res"
    printf '%s_MODE=%s\n' "$(printf '%s' "$d" | tr '[:lower:]' '[:upper:]')" "${res%%:*}" >> "$CONF"
done
log "configure: wrote $CONF"
# The toolchain (g++, flex, cmake, ...) is required from the system (check.sh).
