#!/usr/bin/env python3
"""Check release selection on a root Debian VM without downloading or installing."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('bootstrap', type=Path)
args = parser.parse_args()
if os.geteuid() != 0:
    parser.error('run on a disposable Debian VM as root')
bootstrap = args.bootstrap.resolve()
with tempfile.TemporaryDirectory(prefix='uber-bootstrap-test-') as tmp:
    work = Path(tmp)
    curl = work / 'curl'
    curl.write_text('''#!/usr/bin/python3
import json, os, sys
url = sys.argv[-1]
with open(os.environ['BOOTSTRAP_TEST_LOG'], 'a') as log:
    log.write(url + '\\n')
if url.startswith('https://api.github.com/'):
    print(json.dumps([
        {'tag_name': 'v9.8.7-alpha.1', 'prerelease': True, 'draft': False},
        {'tag_name': 'v9.8.6', 'prerelease': False, 'draft': False},
    ]))
else:
    sys.exit(22)  # Stop before any archive or setup script can run.
''')
    curl.chmod(0o755)
    env = dict(os.environ, PATH=str(work) + ':' + os.environ['PATH'])
    for options, version, selects_latest in [
        (['--version', '0.1.0-alpha.1'], '0.1.0-alpha.1', False),
        (['--prerelease'], '9.8.7-alpha.1', True),
        ([], '9.8.6', True),
    ]:
        log = work / 'requests'
        log.write_text('')
        env['BOOTSTRAP_TEST_LOG'] = str(log)
        result = subprocess.run(['bash', str(bootstrap), *options, '--yes'],
                                env=env, capture_output=True, text=True)
        urls = log.read_text().splitlines()
        expected = ('https://github.com/UberPanel/uberpanel/releases/download/'
                    f'v{version}/uberpanel-{version}.tar.gz')
        assert result.returncode != 0, 'mock download must stop installation'
        assert urls and urls[-1] == expected, (options, urls, result.stderr)
        assert any('api.github.com' in url for url in urls) == selects_latest
print('PASS: explicit, prerelease and stable selection survive Debian OS metadata; no downloads')
