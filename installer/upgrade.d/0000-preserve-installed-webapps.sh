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
# Legacy updaters did not back up the hook ledger. Keep rollback/re-upgrade safe.
python3 - "$backup" <<'PYCODE'
import json, os, shutil, sys, tempfile
from pathlib import Path
saved = Path(sys.argv[1] + '.sys')
saved.mkdir(mode=0o700, exist_ok=True)
manifest = saved / 'manifest.json'
entries = json.loads(manifest.read_text()) if manifest.exists() else {}
ledger = '/var/lib/uberpanel/upgrade.d.done'
if ledger not in entries:
    if Path(ledger).is_file():
        shutil.copy2(ledger, saved / 'hook-ledger')
        entries[ledger] = 'hook-ledger'
    else:
        entries[ledger] = None
    descriptor, temporary = tempfile.mkstemp(dir=saved)
    try:
        with os.fdopen(descriptor, 'w') as stream:
            json.dump(entries, stream)
        os.replace(temporary, manifest)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
PYCODE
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
