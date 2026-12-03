#!/usr/bin/env bash
# Restore the normal password form handler in the bundled phpPgAdmin.
set -euo pipefail
library="$PANEL_DIR/3rdparty/phppgadmin/libraries/lib.inc.php"
if [[ -f "$library" ]]; then
    tmp="$(mktemp "${library}.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    unzip -p "$PANEL_DIR/scripts/addons/phppgadmin.zip" phppgadmin/libraries/lib.inc.php > "$tmp"
    [[ -s "$tmp" ]]
    chown --reference="$library" "$tmp"
    chmod --reference="$library" "$tmp"
    mv "$tmp" "$library"
fi
