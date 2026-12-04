#!/usr/bin/env python3
"""Exercise the updater's real rsync operation in isolated temporary directories."""
import argparse
import os
from pathlib import Path
import runpy
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('updater', type=Path)
args = parser.parse_args()
if os.geteuid() != 0:
    parser.error('run on a disposable installed VM as root')
updater = runpy.run_path(str(args.updater))
with tempfile.TemporaryDirectory(prefix='uber-update-state-') as tmp:
    source, target = Path(tmp) / 'source', Path(tmp) / 'target'
    (source / 'media').mkdir(parents=True)
    (source / 'media/shipped.svg').write_text('new artwork')
    (source / 'code.py').write_text('new code')
    fixtures = {
        '3rdparty/phpmyadmin/index.php': 'installed application',
        '3rdparty/phpmyadmin/config.inc.php': 'private application configuration',
        'plugin/custom.conf': 'administrator plugin configuration',
        'etc/local.conf': 'local configuration',
        'modules/custom.py': 'administrator module',
        'media/upload.txt': 'customer upload',
    }
    for name, contents in fixtures.items():
        path = target / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents)
        path.chmod(0o600)
    for _ in range(2):
        updater['rsync_panel'](str(source), str(target))
        for name, contents in fixtures.items():
            path = target / name
            assert path.read_text() == contents, name
            assert path.stat().st_mode & 0o777 == 0o600, name
        assert (target / 'code.py').read_text() == 'new code'
        assert (target / 'media/shipped.svg').read_text() == 'new artwork'
print('PASS: repeated real rsync preserves PHP applications, plugin config and runtime state')
with tempfile.TemporaryDirectory(prefix='uber-hook-ledger-') as tmp:
    work = Path(tmp)
    ledger = work / 'upgrade.d.done'
    assert str(Path(updater['STATE']) / 'upgrade.d.done') in updater['system_files'](str(work))
    context = updater['backup_system_files'].__globals__
    original_files, original_run = context['system_files'], context['run']
    try:
        context['system_files'] = lambda _: [str(ledger)]
        context['run'] = lambda _: None  # Do not reload the real VM's systemd for this fixture.
        for exists in (True, False):
            if exists:
                ledger.write_text('old-hook.sh\n')
            elif ledger.exists():
                ledger.unlink()
            backup = str(work / ('present' if exists else 'absent'))
            updater['backup_system_files'](str(work), backup)
            ledger.write_text('old-hook.sh\nnew-hook.sh\n')
            updater['restore_system_files'](backup)
            assert ledger.exists() == exists
            if exists:
                assert ledger.read_text() == 'old-hook.sh\n'
    finally:
        context['system_files'], context['run'] = original_files, original_run
print('PASS: rollback restores an existing hook ledger and removes a newly introduced ledger')
