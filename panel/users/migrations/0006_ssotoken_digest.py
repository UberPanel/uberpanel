"""Index token digests without truncating existing external SSO credentials."""
from django.db import migrations, models


SCHEMA = """
CREATE TABLE IF NOT EXISTS sso_tokens (
    id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    token VARCHAR(500) NOT NULL,
    token_hash VARCHAR(64) NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_user_id (user_id),
    UNIQUE INDEX uniq_sso_token_hash (token_hash)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
"""


def upgrade(apps, schema_editor):
    connection = schema_editor.connection
    with connection.cursor() as cursor:
        cursor.execute(SCHEMA)
        cursor.execute('ALTER TABLE sso_tokens ADD COLUMN IF NOT EXISTS token_hash VARCHAR(64) NULL')
        cursor.execute('UPDATE sso_tokens SET token_hash = SHA2(token, 256) WHERE token_hash IS NULL')
        cursor.execute('CREATE UNIQUE INDEX IF NOT EXISTS uniq_sso_token_hash ON sso_tokens (token_hash)')
        constraints = connection.introspection.get_constraints(cursor, 'sso_tokens')
        for name, constraint in constraints.items():
            if constraint['unique'] and constraint['columns'] == ['token']:
                cursor.execute('ALTER TABLE sso_tokens DROP INDEX ' + connection.ops.quote_name(name))


class Migration(migrations.Migration):
    atomic = False  # MariaDB schema statements commit individually; all steps are resumable.
    dependencies = [('users', '0005_package_profile_pkg_id_domain_dns_record')]
    operations = [migrations.SeparateDatabaseAndState(
        database_operations=[migrations.RunPython(upgrade, migrations.RunPython.noop)],
        state_operations=[migrations.CreateModel(
            name='SSOToken',
            fields=[
                ('id', models.AutoField(primary_key=True, serialize=False)),
                ('user_id', models.IntegerField()),
                ('token', models.CharField(max_length=500)),
                ('token_hash', models.CharField(max_length=64, null=True, unique=True)),
                ('created_at', models.DateTimeField(auto_now_add=True)),
            ],
            options={'db_table': 'sso_tokens', 'indexes': [models.Index(fields=['user_id'], name='idx_user_id')]},
        )],
    )]
