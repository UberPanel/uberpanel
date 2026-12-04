#!/usr/bin/env bash
# Disable the proprietary add-on without deleting packages or scan results.
set -euo pipefail
: "${PANEL_DIR:?}"
archive=/var/lib/uberpanel/disabled-addons/imunifyav
install -d -m 0700 "$archive"
preserve() {
    local source="$1" name="$2"
    [[ -e "$source" ]] || return 0
    if [[ -e "$archive/$name" ]]; then
        name="$name.$(date +%s%N)"
    fi
    mv -- "$source" "$archive/$name"
}
preserve "$PANEL_DIR/plugin/imunifyfav.conf" plugin.conf
preserve /etc/sysconfig/imunify360/integration.conf integration.conf
for job in /etc/cron.d/imunify*; do
    preserve "$job" "$(basename "$job")"
done
# Stop unattended package refreshes for this disabled proprietary add-on.
for source in /etc/apt/sources.list.d/imunify*.list /etc/apt/sources.list.d/imunify*.sources; do
    preserve "$source" "$(basename "$source")"
done
units="$(systemctl list-unit-files 'imunify*' --no-legend --no-pager)"
while read -r unit rest; do
    [[ "$unit" =~ ^imunify[^/]*\.(service|socket|timer|path)$ ]] || continue
    systemctl mask --now "$unit"
done <<< "$units"
