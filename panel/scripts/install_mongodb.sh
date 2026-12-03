#!/usr/bin/env bash
# MongoDB 8.0, using the official signed repository only.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root.' >&2; exit 1; }
. /etc/os-release
if [[ "$ID" != debian || "$VERSION_ID" != 12 ]]; then
    echo 'MongoDB server add-on is supported on Debian 12 only. MongoDB does not currently publish mongodb-org server packages for Debian 13; no changes made.' >&2
    exit 1
fi
ADMIN_USER="${1:-}"
ADMIN_PASS="${2:-}"
[[ -n "$ADMIN_USER" && -n "$ADMIN_PASS" ]] || {
    echo 'Usage: install_mongodb.sh <admin-user> <nonempty-password>' >&2; exit 2;
}
arch="$(dpkg --print-architecture)"
[[ "$arch" == amd64 ]] || { echo 'MongoDB Debian server packages require amd64.' >&2; exit 1; }
if command -v mongod >/dev/null && ! mongod --version | sed -n '1p' | grep -q 'v8\.'; then
    echo 'An older MongoDB server exists. Upgrade it using the official MongoDB upgrade procedure before rerunning this add-on.' >&2
    exit 1
fi
PROJECT_DIR="$(cat /etc/olspanel/base_dir)"
ADDONS="$(cd "$(dirname "$0")" && pwd)/addons"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q curl gnupg python3-yaml php-mongodb
key="$(mktemp)"
trap 'rm -f "$key"' EXIT
curl --fail --silent --show-error --location https://pgp.mongodb.com/server-8.0.asc -o "$key"
gpg --batch --yes --dearmor -o /usr/share/keyrings/mongodb-server-8.0.gpg "$key"
chmod 644 /usr/share/keyrings/mongodb-server-8.0.gpg
printf '%s\n' 'deb [arch=amd64 signed-by=/usr/share/keyrings/mongodb-server-8.0.gpg] https://repo.mongodb.org/apt/debian bookworm/mongodb-org/8.0 main' > /etc/apt/sources.list.d/mongodb-org-8.0.list
apt-get update -q
apt-get install -y -q mongodb-org mongodb-mongosh
# Enable authorization before starting; the localhost exception permits only the
# first admin creation. Never temporarily disable authentication on a live DB.
backup="$(mktemp)"
cp -p /etc/mongod.conf "$backup"
restore_config() {
    cp -p "$backup" /etc/mongod.conf
    systemctl restart mongod || true
    rm -f "$backup"
}
trap restore_config ERR
python3 - <<'PY'
import pathlib, yaml
p = pathlib.Path('/etc/mongod.conf')
config = yaml.safe_load(p.read_text()) or {}
config.setdefault('net', {})['bindIp'] = '127.0.0.1'
config.setdefault('security', {})['authorization'] = 'enabled'
# Older installers disabled the first-user localhost exception permanently.
config.setdefault('setParameter', {}).pop('enableLocalhostAuthBypass', None)
p.write_text(yaml.safe_dump(config, sort_keys=False))
PY
systemctl enable --now mongod
systemctl restart mongod
export ADMIN_USER ADMIN_PASS
for attempt in {1..30}; do
    if mongosh --quiet --host 127.0.0.1 --eval 'quit(db.adminCommand({ping:1}).ok ? 0 : 1)' >/dev/null 2>&1; then break; fi
    sleep 1
done
mongosh --quiet --host 127.0.0.1 --file /dev/stdin <<'JS'
const admin = db.getSiblingDB('admin');
const user = process.env.ADMIN_USER;
const password = process.env.ADMIN_PASS;
let authenticated = false;
try { authenticated = !!admin.auth(user, password).ok; } catch (e) {
    if (e.code !== 18) throw e;
}
if (!authenticated) {
    admin.createUser({user, pwd: password, roles: [{role: 'root', db: 'admin'}]});
}
if (!admin.auth(user, password).ok) throw new Error('Admin authentication failed');
print('Admin authentication verified.');
JS
unset ADMIN_PASS
trap - ERR
rm -f "$backup"
mkdir -p "$PROJECT_DIR/modules"
unzip -o "$ADDONS/mongodb_module.zip" -d "$PROJECT_DIR/modules"
if [[ ! -d "$PROJECT_DIR/3rdparty/phpmymongo" ]]; then
    install_cp_plugin "$ADDONS/phpmymongo.zip"
fi
systemctl restart cp
echo 'MongoDB installed with authentication enabled and a localhost-only listener.'
