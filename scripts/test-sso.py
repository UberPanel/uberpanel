#!/usr/bin/env python3
"""Run on a disposable installed VM AFTER smoke-test.sh has created its fixtures."""
from concurrent.futures import ThreadPoolExecutor
import json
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


def ticket():
    response = session.get(base + '/phpmyadmin_view/', allow_redirects=False)
    query = parse_qs(urlparse(response.headers['Location']).query)
    assert set(query) == {'sso_token'}
    assert response.headers['Referrer-Policy'] == 'no-referrer'
    return query['sso_token'][0], response.headers['Location']


def redeem(token, purpose='phpmyadmin'):
    return requests.post(base + '/internal/sso/redeem/', data={'token': token, 'purpose': purpose}, verify=False)


value, location = ticket()
responses = list(ThreadPoolExecutor(2).map(lambda _: redeem(value), range(2)))
assert sorted(r.status_code for r in responses) == [200, 403]
assert all(r.headers['Cache-Control'] == 'no-store' for r in responses)
assert session.get(base + location).status_code == 403
print('PASS atomic single-use redemption across concurrent requests; replay rejected')
value, _ = ticket()
assert redeem(value, 'roundcube').status_code == 403
assert redeem(value).status_code == 403
assert requests.get(base + '/internal/sso/redeem/', verify=False).status_code == 405
assert session.get(base + '/3rdparty/phpmyadmin/auto_login.php?password=legacy').status_code == 403
logout = session.get(base + '/3rdparty/phpmyadmin/auto_login.php?logout=https://example.invalid/', allow_redirects=False)
assert logout.headers['Location'] == base + '/'
print('PASS purpose isolation, POST-only exchange, legacy password rejection and fixed logout target')

page = session.get(base + '/webmail_service/info@smoke.test/')
csrf = re.search(r'name="csrfmiddlewaretoken" value="([^"]+)', page.text)[1]
response = session.post(base + '/webmail_service/info@smoke.test/', data={'plugin_name': 'roundcube', 'csrfmiddlewaretoken': csrf}, headers={'Referer': base + '/webmail_service/info@smoke.test/'}, allow_redirects=False)
assert 'sso_token=' in response.headers['Location']
assert 'Mail-Pass-2026x' not in str(response.headers)
assert all(not cookie.value for cookie in response.cookies if 'AUTOLOGIN' in cookie.name)
mail = session.get(base + response.headers['Location'])
assert 'Roundcube Webmail :: Inbox' in mail.text
print('PASS Roundcube ticket login without browser password cookies')

# Exercise expiry with a clock-controlled fixture rather than waiting one minute.
sys.path.insert(0, '/usr/local/olspanel/mypanel')
import os
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'user_management.settings')
import django
django.setup()
from django.test import override_settings
from users.app_sso import issue, consume, redeem as redeem_view
from django.test import RequestFactory
for peer in ('192.0.2.1', '::ffff:192.0.2.1'):
    request = RequestFactory().post('/internal/sso/redeem/', REMOTE_ADDR=peer, HTTP_X_FORWARDED_FOR='127.0.0.1')
    assert redeem_view(request).status_code == 403
print('PASS non-loopback callers rejected regardless of forwarded headers')
with tempfile.TemporaryDirectory() as directory, override_settings(BASE_DIR=directory):
    value = issue('roundcube', 'test', 'not-a-real-password')
    path = next((Path(directory) / 'etc/app-sso').iterdir())
    assert path.stat().st_mode & 0o777 == 0o600
    data = json.loads(path.read_text())
    data['expires'] = 0
    path.write_text(json.dumps(data))
    assert consume(value, 'roundcube') is None
    assert not list(path.parent.iterdir())
print('PASS expiration, private ticket files and consumed-file cleanup')
