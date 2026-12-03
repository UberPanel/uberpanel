#!/usr/bin/env bash
# Debian PostgreSQL add-on. Never enable trust authentication to provision roles.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root.' >&2; exit 1; }
. /etc/os-release
[[ "$ID" == debian && "$VERSION_ID" =~ ^(12|13)$ ]] || {
    echo 'PostgreSQL add-on requires Debian 12 or 13.' >&2; exit 1;
}
ADMIN_USER="${1:-}"
ADMIN_PASS="${2:-}"
[[ "$ADMIN_USER" =~ ^[a-z_][a-z0-9_]{0,62}$ && -n "$ADMIN_PASS" ]] || {
    echo 'Usage: install_postgresql.sh <admin-role> <nonempty-password>' >&2; exit 2;
}
PROJECT_DIR="$(cat /etc/olspanel/base_dir)"
ADDONS="$(cd "$(dirname "$0")" && pwd)/addons"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q postgresql postgresql-contrib php-pgsql
systemctl enable --now postgresql
# Repair authentication left by older installers without ever allowing trust.
cluster="$(pg_lsclusters --no-header | awk '$3 == 5432 {print $1 "/" $2}')"
[[ -n "$cluster" && "$cluster" != *$'\n'* ]] || {
    echo 'Expected exactly one PostgreSQL cluster on port 5432.' >&2; exit 1;
}
hba="/etc/postgresql/$cluster/pg_hba.conf"
backup="$(mktemp)"
cp -p "$hba" "$backup"
restore_hba() {
    cp -p "$backup" "$hba"
    pg_ctlcluster "${cluster%/*}" "${cluster#*/}" reload || true
    rm -f "$backup"
}
trap restore_hba ERR
python3 - "$hba" <<'PYHBA'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
begin, end = '# BEGIN UberPanel localhost authentication', '# END UberPanel localhost authentication'
if begin in s:
    s = s[:s.index(begin)] + s[s.index(end) + len(end):].lstrip('\n')
p.write_text(begin + '\nlocal all postgres peer\nlocal all all scram-sha-256\nhost all all 127.0.0.1/32 scram-sha-256\nhost all all ::1/128 scram-sha-256\n' + end + '\n' + s)
PYHBA
pg_ctlcluster "${cluster%/*}" "${cluster#*/}" reload
# Debian peer authentication lets root provision via the postgres OS account.
# psql quotes identifier and literal variables, including passwords containing quotes.
# Feed variables on stdin so provisioning adds no password-bearing process arguments.
export ADMIN_USER ADMIN_PASS
python3 - <<'PY' | runuser -u postgres -- psql -X -v ON_ERROR_STOP=1 -q
import os
# psql meta-command arguments need backslashes and quotes escaped independently.
def argument(value):
    return "'" + value.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n').replace('\r', '\\r') + "'"
print('\\set role ' + argument(os.environ['ADMIN_USER']))
print('\\set password ' + argument(os.environ['ADMIN_PASS']))
print("SELECT format('CREATE ROLE %I', :'role') WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = :'role') \\gexec")
print("SET password_encryption = 'scram-sha-256';")
print('ALTER ROLE :"role" WITH LOGIN SUPERUSER PASSWORD :\'password\';')
print("ALTER SYSTEM SET listen_addresses = 'localhost';")
print("ALTER SYSTEM SET password_encryption = 'scram-sha-256';")
PY
unset ADMIN_PASS
systemctl restart postgresql
trap - ERR
rm -f "$backup"
mkdir -p "$PROJECT_DIR/modules"
unzip -o "$ADDONS/postgresql_module.zip" -d "$PROJECT_DIR/modules"
if [[ ! -d "$PROJECT_DIR/3rdparty/phppgadmin" ]]; then
    install_cp_plugin "$ADDONS/phppgadmin.zip"
fi
# Older bundled phpPgAdmin disabled the normal password form handler.
unzip -p "$ADDONS/phppgadmin.zip" phppgadmin/libraries/lib.inc.php > "$PROJECT_DIR/3rdparty/phppgadmin/libraries/lib.inc.php"
systemctl restart cp
echo "PostgreSQL admin role $ADMIN_USER is ready; connections are restricted to localhost."
