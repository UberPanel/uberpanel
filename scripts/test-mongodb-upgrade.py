#!/usr/bin/env python3
"""Verify disposable upgrade fixtures; credentials stay in a private VM file.

Fixture database `upgradefixture`: appuser authenticates with the supplied password,
contains alpha/beta documents and a counter index. Run after the explicit upgrade.
"""
import argparse
import json
from pathlib import Path
import subprocess
import sys

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--credentials', type=Path, required=True)
parser.add_argument('--backup-dir', type=Path, required=True)
args = parser.parse_args()
sys.path.insert(0, '/usr/local/olspanel/mypanel/scripts')
import upgrade_mongodb
credentials = json.loads(args.credentials.read_text())
result = upgrade_mongodb.mongo("""
const fixture=db.getSiblingDB('upgradefixture');
if (!fixture.auth('appuser',process.env.MONGO_UPGRADE_PASSWORD).ok) throw new Error('App authentication failed');
const alpha=fixture.documents.findOne({_id:'alpha'});
const beta=fixture.documents.findOne({_id:'beta'});
if (!alpha.nested.retained || alpha.data!=='before upgrade' || beta.counter!==42 || fixture.documents.countDocuments({})!==2)
 throw new Error('Data mismatch');
if (!fixture.documents.getIndexes().some(i=>i.key.counter===1)) throw new Error('Index missing');
fixture.documents.insertOne({_id:'after',verified:true});
if (!fixture.documents.findOne({_id:'after'}).verified) throw new Error('Post-upgrade write failed');
fixture.documents.deleteOne({_id:'after'});
print('PASS application-user authentication, documents, index and post-upgrade write/read');
""", credentials)
print(result.strip())
assert (args.backup_dir / 'SUCCESS').exists()
subprocess.run(['sha256sum', '-c', 'SHA256SUMS'], cwd=args.backup_dir,
               check=True, stdout=subprocess.DEVNULL)
assert (args.backup_dir / 'data/WiredTiger').is_file()
assert (args.backup_dir / 'data-owner.json').is_file()
print('PASS cold snapshot, original package checksums and ownership metadata retained')
# A second invocation must refuse; no additional backups or package changes.
newbackup = args.backup_dir.with_name('must-not-be-created')
assert not newbackup.exists()
result = subprocess.run([sys.executable, '/usr/local/olspanel/mypanel/scripts/upgrade_mongodb.py',
                         '--to','9.0','--credentials',str(args.credentials),'--backup-dir',str(newbackup),
                         '--clients-stopped','--compatibility-reviewed'], text=True, capture_output=True)
assert result.returncode != 0 and not newbackup.exists()
print('PASS explicit same-series rerun refused before changes')
