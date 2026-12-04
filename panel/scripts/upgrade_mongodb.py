#!/usr/bin/env python3
"""Explicit, offline-backed standalone MongoDB 8.0 -> 9.0 upgrade.

Never invoked by install/update hooks. See docs/mongodb-upgrades.md.
"""
import argparse
import fcntl
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import time


def command(argv, **kwargs):
    return subprocess.run(argv, check=True, text=True, capture_output=True, **kwargs).stdout


def mongo(script, credentials):
    environment = {'PATH': '/usr/bin:/bin', 'HOME': '/root', 'LANG': 'C.UTF-8',
                   'MONGO_UPGRADE_USER': credentials['username'],
                   'MONGO_UPGRADE_PASSWORD': credentials['password']}
    prelude = """
const admin=db.getSiblingDB('admin');
if (!admin.auth(process.env.MONGO_UPGRADE_USER,process.env.MONGO_UPGRADE_PASSWORD).ok)
 throw new Error('Authentication failed');
"""
    return command(['mongosh', '--quiet', '--host', '127.0.0.1', '--port', '27017',
                    '--file', '/dev/stdin'], input=prelude + script, env=environment)


INVENTORY = """
const result={};
for (const item of admin.adminCommand({listDatabases:1}).databases) {
 if (['admin','config','local'].includes(item.name)) continue;
 const database=db.getSiblingDB(item.name);
 const hash=database.runCommand({dbHash:1});
 if (!hash.ok) throw new Error('Cannot hash database');
 result[item.name]=hash.collections;
}
print(JSON.stringify(result));
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--to', required=True, choices=['9.0'])
    parser.add_argument('--credentials', type=Path, required=True,
                        help='root-owned mode 0600 JSON with username and password')
    parser.add_argument('--backup-dir', type=Path, required=True,
                        help='new absolute directory on a filesystem with space for a cold copy')
    parser.add_argument('--clients-stopped', action='store_true', required=True)
    parser.add_argument('--compatibility-reviewed', action='store_true', required=True)
    args = parser.parse_args()
    if os.geteuid() != 0:
        parser.error('Run as root')
    lock = open('/run/uberpanel-mongodb-upgrade.lock', 'w')
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    osrelease = dict(line.split('=', 1) for line in Path('/etc/os-release').read_text().splitlines() if '=' in line)
    if osrelease.get('ID', '').strip('"') != 'debian' or osrelease.get('VERSION_ID', '').strip('"') not in ('12', '13'):
        parser.error('Debian 12/13 only')
    if command(['dpkg', '--print-architecture']).strip() != 'amd64':
        parser.error('amd64 only')
    if osrelease['VERSION_ID'].strip('"') == '13':
        parser.error('No vendor-supported 8.x source on Debian 13; keep its MongoDB 9.0 installation on the current series')
    suite = 'bookworm'
    fd = os.open(args.credentials, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd) as stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != 0 or stat.S_IMODE(info.st_mode) != 0o600 or info.st_nlink != 1:
            parser.error('Credentials must be a root-owned regular mode 0600 file with one link')
        credentials = json.load(stream)
    if not all(isinstance(credentials.get(k), str) and credentials[k] for k in ('username', 'password')):
        parser.error('Missing credentials')
    if not command(['mongod', '--version']).startswith('db version v8.0.'):
        parser.error('Only MongoDB 8.0 -> 9.0 is implemented; reruns refuse a series switch')
    # Reject clusters, custom data paths, listeners, disabled auth, custom launch flags.
    state = json.loads(mongo("""
const options=admin.adminCommand({getCmdLineOpts:1}).parsed;
const hello=admin.adminCommand({hello:1});
const fcv=admin.adminCommand({getParameter:1,featureCompatibilityVersion:1}).featureCompatibilityVersion;
print(JSON.stringify({options,hello,fcv}));
""", credentials).strip())
    options = state['options']
    if (options.get('replication') or options.get('sharding') or state['hello'].get('setName') or
            state['hello'].get('msg') == 'isdbgrid' or state['fcv'] != {'version': '8.0'} or
            options.get('storage', {}).get('dbPath') != '/var/lib/mongodb' or
            options.get('security', {}).get('authorization') != 'enabled' or
            options.get('net', {}).get('bindIp') not in ('127.0.0.1', 'localhost') or
            options.get('net', {}).get('port', 27017) != 27017):
        parser.error('Only authorized localhost standalone instances, default data path and stable FCV 8.0 are accepted')
    data = Path('/var/lib/mongodb')
    if data.is_symlink() or any(p.is_symlink() for p in data.rglob('*')):
        parser.error('Data path must contain no symlinks')
    backup = args.backup_dir
    if not backup.is_absolute() or backup.exists() or backup.is_symlink():
        parser.error('Backup directory must be a new absolute path')
    parent = backup.parent.resolve(strict=True)
    if parent == data or data in parent.parents:
        parser.error('Backup must be outside the database directory')
    if shutil.disk_usage(parent).free < sum(p.stat().st_size for p in data.rglob('*') if p.is_file()) * 2 + 512 * 1024**2:
        parser.error('Insufficient backup/package space')
    # Refuse unknown MongoDB source definitions instead of silently overriding them.
    sources = list(Path('/etc/apt/sources.list.d').glob('*'))
    previous = Path('/etc/apt/sources.list.d/mongodb-org-8.0.list')
    target = Path('/etc/apt/sources.list.d/mongodb-org-9.0.list')
    for source in sources + [Path('/etc/apt/sources.list')]:
        if source.is_file() and 'repo.mongodb.org' in source.read_text() and source != previous:
            parser.error('Unexpected MongoDB repository definition: ' + str(source))
    if target.exists():
        parser.error('Target repository already exists')
    inventory = json.loads(mongo(INVENTORY, credentials).strip())
    backup.mkdir(mode=0o700)
    (backup / 'inventory.json').write_text(json.dumps(inventory, sort_keys=True))
    shutil.copy2('/etc/mongod.conf', backup / 'mongod.conf')
    package_versions = [line[4:] for line in command(['dpkg-query', '-W', '-f=${db:Status-Abbrev} ${Package}=${Version}\n', 'mongodb-org*']).splitlines() if line.startswith('ii  ')]
    (backup / 'packages.txt').write_text('\n'.join(package_versions) + '\n')
    (backup / 'debs').mkdir(mode=0o700)
    command(['apt-get', 'download'] + package_versions, cwd=backup / 'debs')
    import hashlib
    (backup / 'SHA256SUMS').write_text(''.join(hashlib.sha256(p.read_bytes()).hexdigest() + '  debs/' + p.name + '\n'
                                              for p in sorted((backup / 'debs').glob('*.deb'))))
    if previous.exists():
        shutil.copy2(previous, backup / previous.name)
    # No automatic recovery after a package change: retain the cold snapshot and
    # old package inventory. Never start an old binary against a new data format.
    phase = 'preparation'
    try:
        command(['systemctl', 'stop', 'mongod'])
        if command(['systemctl', 'is-active', 'mongod']) == 'active\n':
            raise RuntimeError('Database did not stop')
    except subprocess.CalledProcessError as error:
        # is-active exits 3 for the expected inactive state.
        if error.cmd != ['systemctl', 'is-active', 'mongod'] or error.returncode != 3:
            raise
    try:
        phase = 'cold backup'
        shutil.copytree(data, backup / 'data', copy_function=shutil.copy2)
        # copytree does not preserve ownership; record it for cold restoration.
        (backup / 'data-owner.json').write_text(json.dumps({'uid': data.stat().st_uid, 'gid': data.stat().st_gid}))
        phase = 'repository preparation'
        key = backup / 'server-9.asc'
        command(['curl', '--fail', '--silent', '--show-error', '--location', '--proto', '=https', '--proto-redir', '=https',
                 'https://pgp.mongodb.com/server-9.asc', '-o', str(key)])
        keyring = '/usr/share/keyrings/mongodb-server-9.gpg'
        command(['gpg', '--batch', '--yes', '--dearmor', '-o', keyring, str(key)])
        os.chmod(keyring, 0o644)
        if previous.exists():
            previous.rename(backup / 'source.disabled')
        target.write_text(f'deb [arch=amd64 signed-by={keyring}] https://repo.mongodb.org/apt/debian {suite}/mongodb-org/9.0 main\n')
        command(['apt-get', 'update', '-q'])
        packages = ['mongodb-org', 'mongodb-org-database', 'mongodb-org-server', 'mongodb-org-shell',
                    'mongodb-org-mongos', 'mongodb-org-tools', 'mongodb-org-database-tools-extra']
        candidates = command(['apt-cache', 'madison', 'mongodb-org']).splitlines()
        version = next(line.split('|')[1].strip() for line in candidates
                       if line.split('|')[1].strip().startswith('9.0.'))
        # Avoid package postinst starting the server before all packages are ready.
        command(['systemctl', 'mask', '--runtime', 'mongod'])
        phase = 'package upgrade'
        command(['apt-get', 'install', '-y', '-q', '--no-remove'] + [p + '=' + version for p in packages],
                env={**os.environ, 'DEBIAN_FRONTEND': 'noninteractive'})
        command(['systemctl', 'unmask', '--runtime', 'mongod'])
        command(['systemctl', 'daemon-reload'])
        phase = 'authenticated verification'
        command(['systemctl', 'start', 'mongod'])
        for attempt in range(60):
            try:
                after = json.loads(mongo(INVENTORY, credentials).strip())
                break
            except subprocess.CalledProcessError:
                time.sleep(1)
        else:
            raise RuntimeError('Authenticated verification timed out')
        if after != inventory:
            raise RuntimeError('Database hashes changed; keep clients stopped and inspect the backup')
        if not command(['mongod', '--version']).startswith('db version v9.0.'):
            raise RuntimeError('Unexpected server version')
        # Retain old FCV to permit a controlled compatibility burn-in. Finalizing
        # features is a separate manual decision after application validation.
        fcv = json.loads(mongo("print(JSON.stringify(admin.adminCommand({getParameter:1,featureCompatibilityVersion:1}).featureCompatibilityVersion));", credentials).strip())
        if fcv != {'version': '8.0'}:
            raise RuntimeError('Unexpected feature compatibility state')
        (backup / 'SUCCESS').write_text('MongoDB 9.0, authenticated hashes unchanged, FCV 8.0 retained.\n')
        print('Upgrade verified: MongoDB 9.0, authentication and database hashes unchanged; FCV remains 8.0.')
        print('Cold recovery snapshot: ' + str(backup))
    except BaseException:
        print('Upgrade stopped during ' + phase + '. Keep clients stopped. Backup: ' + str(backup), file=sys.stderr)
        print('No automatic binary downgrade or database restoration was attempted.', file=sys.stderr)
        # The runtime mask deliberately stays after package failure to prevent an
        # unattended restart of a partially upgraded deployment.
        raise


if __name__ == '__main__':
    try:
        main()
    except Exception:
        print('MongoDB upgrade failed; use the documented cold recovery procedure.', file=sys.stderr)
        sys.exit(1)
