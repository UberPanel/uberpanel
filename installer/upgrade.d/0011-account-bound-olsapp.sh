#!/usr/bin/env bash
set -euo pipefail
: "${PANEL_DIR:?}" "${RELEASE_ROOT:?}"
installed="$PANEL_DIR/3rdparty/olsapp"
[[ -d "$installed" ]] || exit 0
work="$(mktemp -d "$PANEL_DIR/3rdparty/.olsapp-account.XXXXXX")"
backup="$work/previous"
config="$PANEL_DIR/plugin/olsapp.conf"
changed=0
committed=0
cleanup() {
    local result=$?
    if [[ "$changed" == 1 && "$committed" == 0 ]]; then
        rm -rf "$installed"
        mv "$backup" "$installed"
        if [[ -f "$work/config.previous" ]]; then cp -a "$work/config.previous" "$config"; fi
    fi
    rm -rf "$work"
    exit "$result"
}
trap cleanup EXIT
# Shared executable code is rebuilt from the trusted release, not account-writable
# historical files/symlinks. Site metadata and backups live under each account home.
mkdir -p "$work/3rdparty/olsapp"
cp -a "$RELEASE_ROOT/installer/3rdparty/olsapp/." "$work/3rdparty/olsapp/"
while IFS= read -r -d '' file; do
    /usr/bin/php -l "$file" >/dev/null
done < <(find "$work/3rdparty/olsapp" -type f -name '*.php' -print0)
chown -R -h root:root "$work/3rdparty/olsapp"
find "$work/3rdparty/olsapp" -type d -exec chmod 0755 {} +
find "$work/3rdparty/olsapp" -type f -exec chmod 0644 {} +
# Existing metadata included saved site/database passwords and was world-readable.
# Repair it before publication; root-run old code still works with these private modes.
/usr/local/uberpanel/venv/bin/python "$PANEL_DIR/manage.py" shell -c '
import os, pwd
from users.olsapp_security import private_metadata
for entry in pwd.getpwall():
    if entry.pw_uid and entry.pw_dir == "/home/" + entry.pw_name and os.path.lexists(entry.pw_dir + "/.olsapp"):
        private_metadata(entry)
'
install -d -m 0711 /var/lib/uberpanel/olsapp-sessions
install -m 0644 "$RELEASE_ROOT/installer/3rdparty/olsapp.conf" "$work/config"
[[ ! -f "$config" ]] || cp -a "$config" "$work/config.previous"
mv "$installed" "$backup"
changed=1
mv "$work/3rdparty/olsapp" "$installed"
mv "$work/config" "$config"
committed=1
