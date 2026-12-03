#!/usr/bin/env bash
# Upstream wrote per-user phpMyAdmin passwords and the MariaDB root password world-readable.
set -euo pipefail
PANEL_DIR="${PANEL_DIR:-/usr/local/olspanel/mypanel}"
for f in "$PANEL_DIR"/etc/phpmyadmin_* "$PANEL_DIR"/etc/mysqlPassword; do
  [[ -f "$f" ]] && chmod 600 "$f"
done
exit 0
