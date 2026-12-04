#!/usr/bin/env bash
# Official signed MongoDB repositories: Debian 12 / 8.0, Debian 13 / 9.0.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root.' >&2; exit 1; }
. /etc/os-release
[[ "$ID" == debian ]] || { echo 'MongoDB add-on requires Debian 12 or 13.' >&2; exit 1; }
case "$VERSION_ID" in
    12) mongo_version=8.0; mongo_key_version=8.0; suite=bookworm ;;
    13) mongo_version=9.0; mongo_key_version=9; suite=trixie ;;
    *) echo 'MongoDB add-on requires Debian 12 or 13; no changes made.' >&2; exit 1 ;;
esac
ADMIN_USER="${1:-}"
ADMIN_PASS="${2:-}"
[[ -n "$ADMIN_USER" && -n "$ADMIN_PASS" ]] || {
    echo 'Usage: install_mongodb.sh <admin-user> <nonempty-password>' >&2; exit 2;
}
arch="$(dpkg --print-architecture)"
[[ "$arch" == amd64 ]] || { echo 'MongoDB Debian server packages require amd64.' >&2; exit 1; }
if command -v mongod >/dev/null; then
    installed_version="$(mongod --version)"
    if [[ "$installed_version" != "db version v${mongo_version}."* ]]; then
        echo "An existing MongoDB server uses a different release series. Follow MongoDB's official upgrade procedure to $mongo_version before rerunning this add-on." >&2
        exit 1
    fi
fi
PROJECT_DIR="$(cat /etc/olspanel/base_dir)"
ADDONS="$(cd "$(dirname "$0")" && pwd)/addons"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q curl gnupg python3-yaml php-mongodb
key="$(mktemp)"
trap 'rm -f "$key"' EXIT
curl --fail --silent --show-error --location "https://pgp.mongodb.com/server-$mongo_key_version.asc" -o "$key"
gpg --batch --yes --dearmor -o "/usr/share/keyrings/mongodb-server-$mongo_key_version.gpg" "$key"
chmod 644 "/usr/share/keyrings/mongodb-server-$mongo_key_version.gpg"
printf '%s\n' "deb [arch=amd64 signed-by=/usr/share/keyrings/mongodb-server-$mongo_key_version.gpg] https://repo.mongodb.org/apt/debian $suite/mongodb-org/$mongo_version main" > "/etc/apt/sources.list.d/mongodb-org-$mongo_version.list"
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
