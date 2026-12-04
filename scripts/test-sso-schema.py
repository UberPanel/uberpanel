#!/usr/bin/env python3
"""Disposable installed-VM checks for SQL-managed SSO migration and rollback writes."""
import importlib
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path('/usr/local/olspanel/mypanel')))
os.chdir('/usr/local/olspanel/mypanel')
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'user_management.settings')
import django
django.setup()
from django.db import connection, IntegrityError, transaction
from users.models import SSOToken
from users.function import validate_sso_token

legacy = 'legacy-' + 'x' * 450
if '--seed-legacy' in sys.argv:
    with connection.cursor() as cursor:
        cursor.execute('INSERT INTO sso_tokens (user_id, token) VALUES (%s, %s)', [998877, legacy])
    print('PASS legacy token longer than 255 seeded before migration')
    sys.exit(0)

migration = importlib.import_module('users.migrations.0006_ssotoken_digest')
assert SSOToken.objects.get(user_id=998877).token == legacy
assert validate_sso_token(legacy, user_id=998877)
with connection.schema_editor() as editor:
    migration.upgrade(None, editor)
    migration.upgrade(None, editor)
assert validate_sso_token(legacy, user_id=998877)
with connection.cursor() as cursor:
    constraints = connection.introspection.get_constraints(cursor, 'sso_tokens')
assert not any(c['unique'] and c['columns'] == ['token'] for c in constraints.values())
assert any(c['unique'] and c['columns'] == ['token_hash'] for c in constraints.values())
SSOToken.objects.create(user_id=998878, token='new-' + 'y' * 450)
try:
    with transaction.atomic():
        SSOToken.objects.create(user_id=998879, token='new-' + 'y' * 450)
except IntegrityError:
    pass
else:
    raise AssertionError('Duplicate digest accepted')
with connection.cursor() as cursor:
    cursor.execute('INSERT INTO sso_tokens (user_id, token) VALUES (%s, %s)', [998880, 'old-code-insert'])
assert validate_sso_token('old-code-insert', user_id=998880)
print('PASS long legacy token preserved; digest uniqueness, repeated migration and rollback writes')

with connection.cursor() as cursor:
    cursor.execute('RENAME TABLE sso_tokens TO sso_tokens_vm_test_backup')
try:
    with connection.schema_editor() as editor:
        migration.upgrade(None, editor)
    SSOToken.objects.create(user_id=998881, token='fresh-token')
    assert validate_sso_token('fresh-token', user_id=998881)
    print('PASS migration creates a usable fresh table')
finally:
    with connection.cursor() as cursor:
        cursor.execute('DROP TABLE IF EXISTS sso_tokens')
        cursor.execute('RENAME TABLE sso_tokens_vm_test_backup TO sso_tokens')
SSOToken.objects.filter(user_id__in=[998877, 998878, 998879, 998880]).delete()
