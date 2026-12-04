#!/usr/bin/env bash
set -euo pipefail
: "${PANEL_DIR:?}" "${RELEASE_ROOT:?}"
installed="$PANEL_DIR/3rdparty/olsapp"
[[ -d "$installed" ]] || exit 0
if ! command -v composer >/dev/null; then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y composer
fi
stage="$(mktemp -d "$PANEL_DIR/3rdparty/.olsapp-upgrade.XXXXXX")"
backup="${stage}.previous"
cleanup() {
    local result=$?
    if [[ -d "$backup" && ! -d "$installed" ]]; then mv "$backup" "$installed"; fi
    rm -rf "$stage"
    exit "$result"
}
trap cleanup EXIT
cp -a "$installed/." "$stage/"
rsync -a "$RELEASE_ROOT/installer/3rdparty/olsapp/" "$stage/"
while IFS= read -r -d '' file; do php -l "$file" >/dev/null; done < <(find "$stage" -name '*.php' -print0)
chown -R --reference="$installed" "$stage"
mv "$installed" "$backup"
mv "$stage" "$installed"
rm -rf "$backup"
