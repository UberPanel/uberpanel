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
# Remove only byte-identical obsolete shipped files; preserve local replacements.
while read -r digest relative; do
    file="$stage/$relative"
    if [[ -f "$file" && "$(sha256sum "$file" | cut -d' ' -f1)" == "$digest" ]]; then rm "$file"; fi
done <<'OBSOLETE'
a53ed6e0ee680b0d861c4573d489e6ab7fe1600c2e92b25dd1cdd0bab342451b  assets/appicon/logo.png
93663b85f03b2c8a372bdee36c2b7a9b302c09a0653a9ada3cbceb4e9a151c74  assets/appicon/olsapp_logo.png
a1927678fd8b71e4cbece3c8959f46c70592ec949d72c85fb4b7b2b0216e64ed  apps/laravel/database.sql
545336f2a3ce008d3a50955f3dd4e3626da9f3e37a886fe49b4398d5a7a0c3e6  apps/silverstripe/database.sql
498ed9e3ac1daeb12abffe9526855a5b0c58b404fc90f8e6d8b117305ffac269  assets/vendor/custom-js/jquery.multi-select.html
21743bf151a2b3e17bfb42ac54d7ae17ec7a69698516d7afb2cdd2ff3b65ab02  assets/vendor/charts/morris-bundle/morrisjs.html
OBSOLETE
while IFS= read -r -d '' file; do php -l "$file" >/dev/null; done < <(find "$stage" -name '*.php' -print0)
chown -R --reference="$installed" "$stage"
mv "$installed" "$backup"
mv "$stage" "$installed"
rm -rf "$backup"
