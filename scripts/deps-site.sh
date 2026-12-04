#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Point the OpenFOAM tree at the chosen scotch/metis/fftw WITHOUT editing its
# own etc/ (site overrides), then verify with the tree's own detection: a
# silent "skip scotch" is exactly the failure this step exists to prevent.
. "$(dirname "$0")/common.sh"

log "deps-site: scotch=$SCOTCH_MODE metis=$METIS_MODE fftw=$FFTW_MODE"
cfg="$EXT_PREFIX/site/etc/config.sh"
mkdir -p "$cfg"
if [ "$SCOTCH_MODE" = source ]; then sp="$EXT_PREFIX/scotch"; else sp=system; fi
if [ "$METIS_MODE" = source ]; then mp="$EXT_PREFIX/metis"; else mp=system; fi
if [ "$FFTW_MODE" = source ]; then fp="$EXT_PREFIX/fftw"; else fp=/usr; fi
printf 'export SCOTCH_ARCH_PATH="%s"\n' "$sp" > "$cfg/scotch"
printf 'export METIS_ARCH_PATH="%s"\n'  "$mp" > "$cfg/metis"
printf 'export FFTW_ARCH_PATH="%s"\n'   "$fp" > "$cfg/FFTW"

foam_env
out=$(
    set +eu
    # shellcheck disable=SC1091
    . "$FOAM_TREE/wmake/scripts/have_scotch"
    # shellcheck disable=SC1091
    . "$FOAM_TREE/wmake/scripts/have_metis"
    have_scotch;   hs=$HAVE_SCOTCH
    have_ptscotch; hp=$HAVE_PTSCOTCH
    have_metis;    hm=$HAVE_METIS
    echo "scotch=$hs ptscotch=$hp metis=$hm"
) 2>&1
log "deps-site: detection -> $(printf '%s' "$out" | tr '\n' ' ')"
case "$out" in
    *"scotch=true ptscotch=true metis=true"*) ;;
    *) die "the tree does not detect 64-bit scotch/ptscotch/metis (see above)" ;;
esac
