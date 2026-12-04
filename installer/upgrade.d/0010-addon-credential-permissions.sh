#!/usr/bin/env bash
set -euo pipefail
: "${PANEL_DIR:?}"
for name in mongodbPassword postgresqlPassword; do
    file="$PANEL_DIR/etc/$name"
    [[ ! -f "$file" ]] || chmod 0600 "$file"
done
