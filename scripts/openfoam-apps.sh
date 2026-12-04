#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the applications in apps.list (+ EXTRA_APPS). Resolved by name: the
# tree's layout changes between releases, the executable names do not.
. "$(dirname "$0")/common.sh"

foam_env

app_dir()  # require a Make/files that declares the EXE, so a same-named dir cannot win
{
    local d
    while IFS= read -r d; do
        if grep -Eq "^EXE[[:space:]]*=.*/$1[[:space:]]*\$" "$d/Make/files" 2>/dev/null; then
            printf '%s\n' "$d"; return 0
        fi
    done < <(find "$FOAM_TREE/applications" -type d -name "$1")
}

apps=$(app_names)
missing=""
for app in $apps; do
    dir=$(app_dir "$app")
    if [ -z "$dir" ]; then missing="$missing $app"; else log "apps: $app -> ${dir#"$FOAM_TREE"/}"; fi
done
[ -z "$missing" ] || die "applications not found in this tag:$missing"

for app in $apps; do
    dir=$(app_dir "$app")
    log "apps: building $app"
    ( cd "$dir" && wmake -j ) >>"$LOG" 2>&1 || die "wmake failed for $app (see $LOG)"
done
