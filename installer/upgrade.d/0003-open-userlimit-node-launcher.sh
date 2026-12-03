#!/usr/bin/env bash
# Replace upstream's closed userlimit / node-launcher binaries with the open
# scripts shipped in panel/scripts. Existing limits and node app confs keep working.
set -euo pipefail
S="${PANEL_DIR:-/usr/local/olspanel/mypanel}/scripts"
install -m 0755 "$S/userlimit" /usr/local/bin/userlimit
had_olnode=0
systemctl is-enabled olnode >/dev/null 2>&1 && had_olnode=1
pkill -9 -x node-launcher 2>/dev/null || true
install -m 0755 "$S/node-launcher" /usr/local/bin/node-launcher
install -m 0644 "$S/olnode.service" /etc/systemd/system/olnode.service
systemctl daemon-reload
if [[ $had_olnode -eq 1 ]] || compgen -G "/usr/local/olspanel/node/conf/*.conf" >/dev/null; then
  systemctl enable olnode >/dev/null 2>&1 || true
  systemctl restart olnode || true
fi
