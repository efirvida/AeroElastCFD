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

prefer="${PREFER:-system}"
log "configure: PREFER=$prefer"
{
    echo "# Written by scripts/configure.sh on $(date -u +%Y-%m-%dT%H:%M:%SZ)."
    echo "# Edit freely or override with WITH_<DEP>=system|source."
} > "$CONF"
for d in scotch metis fftw; do
    res=$("detect_$d")
    [ "$prefer" != source ] || res="source: PREFER=source"
    log "configure: $d -> $res"
    printf '%s_MODE=%s\n' "$(printf '%s' "$d" | tr '[:lower:]' '[:upper:]')" "${res%%:*}" >> "$CONF"
done
log "configure: wrote $CONF"
# MPI and the toolchain are required from the system for now (check.sh).
