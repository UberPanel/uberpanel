#!/usr/bin/env python3
"""Run on a disposable installed VM AFTER smoke-test.sh has created its fixtures."""
from concurrent.futures import ThreadPoolExecutor
import json
import pathlib
from pathlib import Path
import re
import sys
import tempfile
from urllib.parse import parse_qs, urlparse

import requests

requests.packages.urllib3.disable_warnings()
base = 'https://127.0.0.1:' + Path('/etc/olspanel/port').read_text().strip()
session = requests.Session()
session.verify = False
login = session.get(base + '/login/')
csrf = re.search(r'name="csrfmiddlewaretoken" value="([^"]+)', login.text)[1]
login = session.post(base + '/login/', data={'username': 'smoketest', 'password': 'Smoke-Pass-2026x', 'csrfmiddlewaretoken': csrf}, headers={'Referer': base + '/login/'})
assert '/login/' not in login.url


import argparse
parser=argparse.ArgumentParser(description='Install apps through HTTP on a disposable smoke-test VM')
parser.add_argument('--prefix',default='app')
parser.add_argument('--policy-only',action='store_true')
parser.add_argument('--apps',nargs='+',choices=['wordpress','laravel','phpbb','silverstripe'],default=['wordpress','laravel'])
args=parser.parse_args()
assert re.fullmatch('[a-z][a-z0-9]{0,7}',args.prefix)
r=session.get(base+'/olsapp_view/')
assert r.status_code==200, r.status_code
assert 'Dashboard' in r.text, 'Application dashboard did not render'
session.headers['X-OLSAPP-CSRF'] = re.search(r'name="olsapp-csrf" content="([^"]+)', r.text)[1]
print('PASS application installer opens through panel authentication')
policy=session.get(base+'/3rdparty/olsapp/index.php?view=overview&app=joomla')
assert policy.status_code==200
assert 'Installation is disabled until this application has a pinned official source and SHA256 checksum.' in policy.text
assert re.search(r'<button[^>]+type="submit"[^>]+disabled',policy.text)
print('PASS unpinned application UI disables installation with an explanation')
for action in ('install_plugin', 'install_themes'):
 blocked = session.post(base+'/3rdparty/olsapp/index.php?view='+action, data={'slug':'test', 'ols_id':'invalid'})
 assert blocked.status_code == 410, (action, blocked.status_code)
 assert blocked.json()['success'] is False
 assert 'SHA256' in blocked.json()['message']
for action in ('search_plugin', 'wordpress_themes_search'):
 blocked = session.get(base+'/3rdparty/olsapp/index.php?view='+action+'&ols_id=invalid')
 assert blocked.status_code == 200
 assert 'downloads are disabled until pinned official sources and SHA256 checksums' in blocked.text
 assert 'installPlugin(' not in blocked.text and 'installThemes(' not in blocked.text
print('PASS unpinned optional plugin/theme endpoints reject before database or network access; UI explains restriction')
if args.policy_only:
 sys.exit(0)
for app in args.apps:
 data={'domain':'smoke.test','http':'1','target_folder':args.prefix+'-'+app,'site_title':'VM '+app,'site_desc':'VM application test','admin_user':'appadmin','admin_pass':'App-Test-2026x','admin_email':'admin@smoke.test','db_name':args.prefix+app,'db_user':args.prefix+app,'db_pass':'DB-Test-2026x','db_host':'localhost','table_prefix':'wp_'}
 r=session.post(base+'/3rdparty/olsapp/index.php?view=start_install&app='+app,data=data,timeout=850)
 try: result=r.json()
 except Exception:
  pathlib.Path('/root/apps-http-failure.txt').write_text(r.text)
  raise AssertionError((app,r.status_code,'non-JSON response saved on VM'))
 assert result.get('success'), (app,result.get('message'))
 print('PASS '+app+' installed through authenticated panel HTTP action')
 site=session.get('http://127.0.0.1/'+args.prefix+'-'+app+'/',headers={'Host':'smoke.test'})
 assert site.status_code==200,(app,site.status_code)
 markers={'wordpress':'WordPress','laravel':'Laravel','phpbb':'phpBB','silverstripe':'Silverstripe'}
 assert markers[app].lower() in site.text.lower() or (app=='silverstripe' and 'Your Site Name' in site.text),app
 print('PASS '+app+' website serves HTTP 200')

 if app in ('phpbb','silverstripe'):
  import subprocess,sys
  subprocess.run([sys.executable,str(pathlib.Path(__file__).with_name('test-app-logins.py')),app,args.prefix],check=True)
