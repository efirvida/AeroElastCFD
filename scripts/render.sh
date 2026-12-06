#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Render a template: every @KEY@ becomes the value of KEY from versions.conf
# (an environment variable of the same name wins, as everywhere else). An @KEY@
# left unresolved is an error, so a typo cannot silently unpin a package.
#   scripts/render.sh <template>  > output
set -euo pipefail
conf="$(cd "$(dirname "$0")/.." && pwd)/versions.conf"
out=$(cat "${1:?usage: render.sh <template>}")
while IFS='=' read -r k v; do
    case "$k" in ''|'#'*) continue ;; esac
    out=${out//@$k@/${!k:-$v}}
done < "$conf"
if left=$(printf '%s\n' "$out" | grep -v '^[[:space:]]*#' | grep -o '@[A-Z0-9_]*@'); then
    echo "render.sh: unresolved in $1: $(printf '%s' "$left" | sort -u | tr '\n' ' ')" >&2
    exit 1
fi
printf '%s\n' "$out"
