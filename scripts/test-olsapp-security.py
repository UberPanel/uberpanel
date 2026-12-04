#!/usr/bin/env python3
"""Disposable installed VMs only, after smoke-test.sh. Never print live credentials."""
import hashlib
import os
from pathlib import Path
import re
import sys
from urllib.parse import urlparse, parse_qs
sys.path.insert(0, '/usr/local/olspanel/mypanel')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'user_management.settings')
import django
django.setup()
from django.test import RequestFactory
from django.contrib.auth import get_user_model
from django.contrib.sessions.backends.db import SessionStore
from users.olsapp_security import execution, capability_directory
import requests
requests.packages.urllib3.disable_warnings()
base='https://127.0.0.1:'+Path('/etc/olspanel/port').read_text().strip()
s=requests.Session(); s.verify=False
r=s.get(base+'/login/'); csrf=re.search(r'name="csrfmiddlewaretoken" value="([^"]+)',r.text)[1]
s.post(base+'/login/',data={'username':'smoketest','password':'Smoke-Pass-2026x','csrfmiddlewaretoken':csrf},headers={'Referer':base+'/login/'})
r=s.get(base+'/olsapp_view/',allow_redirects=False)
assert r.status_code==302
url=r.headers['Location'];query=parse_qs(urlparse(url).query)
assert set(query)=={'sso_token'} and re.fullmatch('[0-9a-f]{64}',query['sso_token'][0])
assert r.headers['Referrer-Policy']=='no-referrer'
# Ticket cannot be transplanted into a second login/session of the same account.
other=requests.Session();other.verify=False
r2=other.get(base+'/login/');c=re.search(r'name="csrfmiddlewaretoken" value="([^"]+)',r2.text)[1]
other.post(base+'/login/',data={'username':'smoketest','password':'Smoke-Pass-2026x','csrfmiddlewaretoken':c},headers={'Referer':base+'/login/'})
assert other.get(base+url).status_code==403
# Obtain another ticket after the deliberately consumed failed transplant.
url=s.get(base+'/olsapp_view/',allow_redirects=False).headers['Location']
r=s.get(base+url)
assert r.status_code==200 and 'Dashboard' in r.text and 'sso_token' not in r.url
assert s.get(base+url).status_code==403
print('PASS opaque single-use, session-bound handoff and clean redirect')
r=s.get(base+'/olsapp_view/')
csrf=re.search('name="olsapp-csrf" content="([^"]+)',r.text)[1]
for cookie in s.cookies:
 assert cookie.name not in {'api','username','userid','email','full_name'}
assert s.get(base+'/3rdparty/olsapp/index.php?ols_session=legacy').status_code==403
assert s.post(base+'/3rdparty/olsapp/index.php?view=install_plugin',data={'ols_id':'bad'}).status_code==403
assert s.get(base+'/3rdparty/olsapp/index.php?view=download&delete_app=does-not-exist').status_code==403
assert s.post(base+'/3rdparty/olsapp/index.php?view=install_plugin',headers={'X-OLSAPP-CSRF':csrf}).status_code==410
for path in ('core/softpanel.php','conf.php','apps/laravel/composer.lock','layout/install.php'):
 assert s.get(base+'/3rdparty/olsapp/'+path).status_code==404,path
print('PASS no credential cookies, legacy handoff rejected, CSRF and private-file protections')
# A malicious old identity cookie cannot select a UID, API principal or PHP session directory.
s.cookies.set('userid','1');s.cookies.set('username','root');s.cookies.set('api','forged')
r=s.get(base+'/olsapp_view/');assert r.status_code==200 and 'Dashboard' in r.text
assert 'root@' not in r.text
user=get_user_model().objects.get(username='smoketest')
request=RequestFactory().get('/');request.user=user;request.session=SessionStore();request.session.create()
with execution(request) as (entry,env):
 assert entry.pw_uid!=0
 assert Path(env['UBERPANEL_OLSAPP_SESSIONS']).stat().st_uid==entry.pw_uid
 assert Path(env['UBERPANEL_OLSAPP_SESSIONS']).stat().st_mode & 0o777==0o700
 token=env['UBERPANEL_OLSAPP_API'];headers={'X-Uberpanel-Olsapp':token,'username':'root'}
 r=requests.post(base+'/api/',headers=headers,verify=False)
 assert r.status_code==200 and r.json()['user_id']==user.pk
 assert requests.post(base+'/api/fix_user_permission/',headers=headers,verify=False,data={'full_path':'/etc'}).status_code==403
 assert requests.post(base+'/api/db_make/',headers=headers,verify=False,data={'dbname':'a`;DROP','dbuser':'bad'}).status_code==403
 # A forwarded IP does not authorize an external request.
 from users.olsapp_security import api_account
 from django.core.exceptions import PermissionDenied
 external=RequestFactory().post('/api/',HTTP_X_UBERPANEL_OLSAPP=token,REMOTE_ADDR='192.0.2.1',HTTP_X_FORWARDED_FOR='127.0.0.1')
 try: api_account(external,'home');raise AssertionError('external capability accepted')
 except PermissionDenied:pass
assert requests.post(base+'/api/',headers=headers,verify=False).status_code==403
assert not (capability_directory()/hashlib.sha256(token.encode()).hexdigest()).exists()
print('PASS account-bound API principal, endpoint/identifier scope, expiry after request, loopback and private sessions')
# Global API remains disabled during a genuine browser handoff.
import configparser, io, subprocess, tempfile
from types import SimpleNamespace
from users.olsapp_security import private_metadata
conf=Path('/usr/local/olspanel/mypanel/etc/conf.ini');original=conf.read_bytes()
try:
 cfg=configparser.ConfigParser();cfg.read_string(original.decode())
 cfg['settings']['api_status']='0';buf=io.StringIO();cfg.write(buf);conf.write_text(buf.getvalue())
 assert s.get(base+'/olsapp_view/').status_code==200
 cfg.read(conf);assert cfg['settings']['api_status']=='0'
finally:conf.write_bytes(original)
metadata=Path('/home/smoketest/.olsapp')
assert metadata.stat().st_mode & 0o777==0o700
assert (metadata/'metadata.sqlite').stat().st_mode & 0o777==0o600
assert subprocess.run(['runuser','-u','nobody','--','test','-r',str(metadata/'metadata.sqlite')]).returncode!=0
assert subprocess.run(['runuser','-u','smoketest','--','test','-w','/usr/local/olspanel/mypanel/3rdparty/olsapp/index.php']).returncode!=0
# Files extracted by the real CGI installation retain the account UID.
files=list(Path('/home/smoketest/public_html').glob('*wordpress/index.php'))
assert all(p.stat().st_uid==entry.pw_uid for p in files)
with tempfile.TemporaryDirectory() as temporary:
 root=Path(temporary);sentinel=root/'sentinel';sentinel.write_text('fixture');sentinel.chmod(0o640)
 fakehome=root/'home';fakehome.mkdir();(fakehome/'.olsapp').symlink_to(root, target_is_directory=True)
 fake=SimpleNamespace(pw_dir=str(fakehome),pw_uid=entry.pw_uid,pw_gid=entry.pw_gid)
 try:private_metadata(fake);raise AssertionError('metadata symlink followed')
 except OSError:pass
 assert sentinel.stat().st_uid==0 and sentinel.stat().st_mode & 0o777==0o640
 (fakehome/'.olsapp').unlink();(fakehome/'.olsapp').mkdir();os.link(sentinel,fakehome/'.olsapp'/'metadata.sqlite')
 try:private_metadata(fake);raise AssertionError('metadata hardlink accepted')
 except PermissionDenied:pass
 assert sentinel.stat().st_uid==0 and sentinel.stat().st_mode & 0o777==0o640
 (fakehome/'.olsapp'/'metadata.sqlite').unlink();private_metadata(fake)
 fresh=(fakehome/'.olsapp'/'metadata.sqlite').stat()
 assert fresh.st_uid==entry.pw_uid and fresh.st_mode & 0o777==0o600
# Exercise the real CGI with a root-service environment canary.
import json
from users.php import php_server
probe=Path('/usr/local/olspanel/mypanel/3rdparty/olsapp/_test_isolation.php')
previous=os.environ.get('UBERPANEL_ROOT_TEST_SECRET')
try:
 probe.write_text('<?php echo json_encode(["uid"=>posix_geteuid(),"leaked"=>getenv("UBERPANEL_ROOT_TEST_SECRET")!==false]);')
 probe.chmod(0o644);os.environ['UBERPANEL_ROOT_TEST_SECRET']='test-fixture'
 request.admin_user=None
 with execution(request) as (identity,environment):
  response=php_server(request,'olsapp/_test_isolation.php',identity.pw_name,identity.pw_name,extra_env=environment)
  assert json.loads(response.content)=={'uid':identity.pw_uid,'leaked':False}
  probe.write_text('<?php file_put_contents("php://stderr","private-error-fixture"); exit(7);')
  failed=php_server(request,'olsapp/_test_isolation.php',identity.pw_name,identity.pw_name,extra_env=environment)
  assert failed.status_code==500 and b'private-error-fixture' not in failed.content
  errorlog=Path('/usr/local/olspanel/mypanel/etc/olsapp-errors.log')
  assert errorlog.stat().st_mode & 0o777==0o600 and b'private-error-fixture' in errorlog.read_bytes()
finally:
 probe.unlink(missing_ok=True)
 if previous is None:os.environ.pop('UBERPANEL_ROOT_TEST_SECRET',None)
 else:os.environ['UBERPANEL_ROOT_TEST_SECRET']=previous
print('PASS real account CGI UID and root-service environment isolation')
print('PASS disabled global API, nonroot CGI ownership, immutable code, private metadata and symlink/hardlink defenses')
print('PASS olsapp security checks')

# Route aliases must receive the same account isolation and private-file policy.
import inspect
from unittest.mock import patch
from django.http import Http404, HttpResponse
from users.views import web_server
from users.php import confined_3rdparty_path
route = inspect.unwrap(web_server)
for alias in ('./olsapp/index.php', '%6flsapp/index.php', 'olsapp//index.php'):
 with patch('users.views.php_server', return_value=HttpResponse('fixture')) as cgi:
  route(request, alias)
  assert cgi.call_args.kwargs['PHP_USER'] == entry.pw_name, alias
  assert cgi.call_args.kwargs['extra_env']['UBERPANEL_OLSAPP_API'], alias
for alias in ('./olsapp/conf.php', '%6flsapp/conf.php', '%256flsapp/index.php'):
 try:route(request, alias);raise AssertionError('private alias accepted: '+alias)
 except Http404:pass
alias = Path('/usr/local/olspanel/mypanel/3rdparty/_test_olsapp_alias')
try:
 alias.symlink_to('olsapp', target_is_directory=True)
 try:confined_3rdparty_path('_test_olsapp_alias/index.php');raise AssertionError('symlink alias accepted')
 except Http404:pass
finally:alias.unlink(missing_ok=True)
print('PASS normalized route account isolation, private-file aliases, repeated encoding and filesystem aliases')

with patch('users.views.php_server', return_value=HttpResponse('fixture')) as cgi, patch('users.views.get_plugin_headers', return_value={}), patch('users.views.get_plugin_config_value', return_value=None):
 route(request, 'roundcube/')
 assert cgi.call_args.args[1] == 'roundcube/'
print('PASS bundled application directory URL retains its trailing slash')
