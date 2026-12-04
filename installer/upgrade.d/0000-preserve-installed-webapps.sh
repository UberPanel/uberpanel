#!/usr/bin/env bash
# Older updaters delete runtime webapps/configs before running release hooks.
# Recover missing files from their pre-update backup before subsequent hooks edit them.
set -euo pipefail
: "${PANEL_DIR:?}"
backup="$(python3 - <<'PY'
from pathlib import Path
files = list(Path('/var/lib/uberpanel/backups').glob('panel-*.tar.gz'))
print(max(files, key=lambda p: (p.stat().st_mtime_ns, p.name)) if files else '')
PY
)"
[[ -n "$backup" ]] || exit 0
stage="$(mktemp -d "$PANEL_DIR/.webapp-recovery.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
python3 - "$backup" > "$stage/roots" <<'PY'
import sys, tarfile
with tarfile.open(sys.argv[1]) as archive:
    names = {member.name.rstrip('/') for member in archive}
for name in ('./3rdparty', './plugin'):
    if name in names:
        print(name)
PY
mapfile -t roots < "$stage/roots"
[[ ${#roots[@]} -gt 0 ]] || exit 0
tar -xzf "$backup" -C "$stage" -- "${roots[@]}"
for name in "${roots[@]}"; do
    mkdir -p "$PANEL_DIR/$name"
    rsync -a --ignore-existing "$stage/$name/" "$PANEL_DIR/$name/"
done
