#!/usr/bin/env bash
set -euo pipefail
: "${PANEL_DIR:?}" "${RELEASE_ROOT:?}"
source_dir="$RELEASE_ROOT/installer/3rdparty"
# Stage each replacement beside its destination; preserve app configuration secrets.
replace_file() {
    local source="$1" destination="$2" temporary
    [[ -d "$(dirname "$destination")" ]] || return 0
    temporary="$(mktemp "${destination}.XXXXXX")"
    cat "$source" > "$temporary"
    chmod 0644 "$temporary"
    [[ ! -f "$destination" ]] || chown --reference="$destination" "$temporary"
    mv -f "$temporary" "$destination"
}
replace_file "$source_dir/sso_client.php" "$PANEL_DIR/3rdparty/sso_client.php"
replace_file "$source_dir/phpmyadmin/auto_login.php" "$PANEL_DIR/3rdparty/phpmyadmin/auto_login.php"
replace_file "$source_dir/roundcube/plugins/olspanellogin/olspanellogin.php" "$PANEL_DIR/3rdparty/roundcube/plugins/olspanellogin/olspanellogin.php"
config="$PANEL_DIR/3rdparty/phpmyadmin/config.inc.php"
if [[ -f "$config" ]]; then
    temporary="$(mktemp "${config}.XXXXXX")"
    sed "/\['LogoutURL'\]/c\\\$cfg['Servers'][\$i]['LogoutURL'] = 'auto_login.php?logout=1';" "$config" > "$temporary"
    chmod --reference="$config" "$temporary"
    chown --reference="$config" "$temporary"
    mv -f "$temporary" "$config"
fi
for config in "$PANEL_DIR/plugin/roundcube.conf" "$PANEL_DIR/plugin/phpmyadmin.conf"; do
    [[ -f "$config" ]] || continue
    temporary="$(mktemp "${config}.XXXXXX")"
    sed '/^header\[HTTP_AUTOLOGIN\(USER\|PASS\)\]=/d' "$config" > "$temporary"
    chmod --reference="$config" "$temporary"
    chown --reference="$config" "$temporary"
    mv -f "$temporary" "$config"
done
