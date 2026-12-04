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
log "configure: mpi -> $res"
printf 'MPI_MODE=%s\n' "${res%%[:]*}" >> "$CONF"
case "$res" in system:*) printf 'MPI_BIN=%s\n' "${res#system:}" >> "$CONF" ;; esac
for d in scotch metis fftw; do
    res=$("detect_$d")
    [ "$prefer" != source ] || res="source: PREFER=source"
    log "configure: $d -> $res"
    printf '%s_MODE=%s\n' "$(printf '%s' "$d" | tr '[:lower:]' '[:upper:]')" "${res%%:*}" >> "$CONF"
done
log "configure: wrote $CONF"
# The toolchain (g++, flex, cmake, ...) is required from the system (check.sh).
