#!/usr/bin/env bash
# Uberpanel system installer. Normally started by /install.sh after the release
# signature has been verified; it can also be run from a checkout:
#   sudo bash installer/setup.sh --source "$PWD"
#
# Everything comes from this source tree, Debian's own repositories, the
# official LiteSpeed repository (pinned keys in installer/keys), PyPI, and the
# official phpMyAdmin / Roundcube release archives (pinned SHA-256 below).
set -Eeuo pipefail

# ---------------------------------------------------------------- settings ---
PANEL_DIR=/usr/local/olspanel/mypanel        # path kept for upstream compatibility
RUNTIME_DIR=/etc/olspanel                     # port, certs, secret key (upstream layout)
UBER_ETC=/etc/uberpanel
VENV=/usr/local/uberpanel/venv
LOG_DIR=/var/log/uberpanel
LOG="$LOG_DIR/install.log"
STATS_URL="https://uberpanel.administraktor.com"

PMA_VERSION=5.2.3
PMA_SHA256=57881348297c4412f86c410547cf76b4d8a236574dd2c6b7d6a2beebe7fc44e3
RC_VERSION=1.6.11
RC_SHA256=a230e432065555bfa27bea3fcf4ac672f2359ef28ad84f5945ea3ccf702e7466
ACME_VERSION=3.1.7
ACME_SHA256=1b674f31aab8844e0ed770d4a5907a777d259f58b476c5f9334cc846832081e7

SRC="" TELEMETRY=1 ASSUME_YES=0 PANEL_PORT="" LSPHP_VERSIONS="81 82 83 84 85"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --source) SRC="$2"; shift 2 ;;
    --no-telemetry) TELEMETRY=0; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    --port) PANEL_PORT="$2"; shift 2 ;;
    --php) LSPHP_VERSIONS="$2"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
[[ "${UBERPANEL_TELEMETRY:-1}" == "0" || "${UBERPANEL_NO_TELEMETRY:-0}" == "1" ]] && TELEMETRY=0
[[ -n "$SRC" ]] || SRC="$(cd "$(dirname "$0")/.." && pwd)"
INST="$SRC/installer"

# ----------------------------------------------------------------- helpers ---
mkdir -p "$LOG_DIR"; chmod 750 "$LOG_DIR"
exec > >(tee -a "$LOG") 2>&1
STEP="start"
step() { STEP="$*"; printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*"; exit 1; }
trap 'rc=$?; printf "\n\033[1;31mInstall failed during: %s (exit %s). Log: %s\033[0m\n" "$STEP" "$rc" "$LOG"' ERR
gen_pw() { tr -dc 'A-Za-z0-9' </dev/urandom | head -c "${1:-24}" || true; }
apt_install() { apt-get install -y -q -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"; }
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a

FQDN="$(hostname -f 2>/dev/null || hostname)"
render() { # render SRC DST — copies a template, replacing %password% and %hostname%
  install -D -m "${3:-0644}" "$1" "$2"
  sed -i -e "s|%password%|$DB_PASS|g" -e "s|%hostname%|$FQDN|g" "$2"
}

# --------------------------------------------------------------- preflight ---
preflight() {
  step "Preflight checks"
  [[ $EUID -eq 0 ]] || die "must run as root"
  . /etc/os-release
  [[ "$ID" == "debian" && "$VERSION_ID" =~ ^(12|13)$ ]] || die "Debian 12 or 13 required (found $PRETTY_NAME)"
  OS_VERSION="$VERSION_ID"; CODENAME="$VERSION_CODENAME"
  [[ -f "$PANEL_DIR/manage.py" ]] && die "a panel is already installed in $PANEL_DIR — use 'uberpanel-update' to upgrade"
  for p in 80 443 3306 25; do
    if [[ -n "$(ss -Hltn "sport = :$p")" ]]; then die "port $p is already in use — install on a fresh server"; fi
  done
  local ram; ram=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)
  (( ram >= 900 )) || die "at least 1 GB RAM is required (found ${ram} MB)"
  local disk; disk=$(df -Pm / | awk 'NR==2{print $4}')
  (( disk >= 8000 )) || die "at least 8 GB free disk space is required on / (found ${disk} MB)"
  [[ -f "$SRC/VERSION" && -d "$SRC/panel" ]] || die "$SRC does not look like an uberpanel source tree"
  VERSION="$(cat "$SRC/VERSION")"
  echo "Uberpanel $VERSION on $PRETTY_NAME ($(uname -m)), ${ram} MB RAM, ${disk} MB free"
  if [[ $ASSUME_YES -eq 0 && -t 0 ]]; then
    echo "This installs a full hosting stack (OpenLiteSpeed, MariaDB, Postfix, Dovecot,"
    echo "Pure-FTPd, PowerDNS) and takes over ports 21/25/53/80/443. Use a fresh server."
    read -r -p "Continue? [y/N] " a; [[ "$a" =~ ^[Yy]$ ]] || exit 1
  fi
}

# ---------------------------------------------------------------- packages ---
install_packages() {
  step "Installing Debian packages"
  echo "postfix postfix/mailname string $(hostname -f 2>/dev/null || hostname)" | debconf-set-selections
  echo "postfix postfix/main_mailer_type string 'Internet Site'" | debconf-set-selections
  echo "pdns-backend-mysql pdns-backend-mysql/dbconfig-install boolean false" | debconf-set-selections
  apt-get update -q
  apt-get -y -q -o Dpkg::Options::=--force-confold upgrade
  apt_install ca-certificates curl wget gnupg unzip zip tar xz-utils rsync cron acl sudo openssl bind9-dnsutils \
    lsb-release procps psmisc iproute2 quota libwww-perl ufw \
    python3 python3-venv python3-dev python3-pip build-essential pkg-config \
    default-libmysqlclient-dev libmariadb-dev-compat \
    mariadb-server mariadb-client \
    postfix postfix-mysql dovecot-core dovecot-imapd dovecot-pop3d dovecot-lmtpd dovecot-mysql \
    pure-ftpd-mysql opendkim opendkim-tools \
    pdns-server pdns-backend-mysql
  # The panel runs bundled PHP tools (phpMyAdmin, Roundcube, app installer)
  # through Debian's php-cgi: 8.2 on bookworm, 8.4 on trixie.
  apt_install composer php-cgi php-cli php-mysql php-mbstring php-zip php-curl php-sqlite3 \
    php-bcmath php-intl php-xml php-gd
  apt_install dovecot-sqlite || true
  PHP_CGI="$(readlink -f /usr/bin/php-cgi)"
  echo "php-cgi: $PHP_CGI"
}

install_litespeed() {
  step "Installing OpenLiteSpeed and LSPHP (official LiteSpeed repository)"
  bash "$SRC/panel/scripts/litespeed-repo.sh"
  apt_install openlitespeed
  local v pkgs ini mm
  for v in $LSPHP_VERSIONS; do
    if ! apt-cache show "lsphp$v" >/dev/null 2>&1; then warn "lsphp$v is not available for $CODENAME, skipping"; continue; fi
    pkgs=("lsphp$v" "lsphp$v-common" "lsphp$v-mysql" "lsphp$v-curl")
    apt-cache show "lsphp$v-intl" >/dev/null 2>&1 && pkgs+=("lsphp$v-intl")
    apt-cache show "lsphp$v-imagick" >/dev/null 2>&1 && pkgs+=("lsphp$v-imagick")
    apt_install "${pkgs[@]}" || { warn "lsphp$v failed to install"; continue; }
    mm="${v:0:1}.${v:1}"
    for ini in "/usr/local/lsws/lsphp$v/etc/php/$mm/litespeed/php.ini" "/usr/local/lsws/lsphp$v/etc/php.ini"; do
      [[ -f "$ini" ]] || continue
      sed -i 's/^upload_max_filesize\s*=.*/upload_max_filesize = 80M/; s/^post_max_size\s*=.*/post_max_size = 80M/' "$ini"
      sed -i 's/^disable_functions\s*=.*/disable_functions = pcntl_alarm,pcntl_fork,pcntl_waitpid,pcntl_wait,pcntl_wifexited,pcntl_wifstopped,pcntl_wifsignaled,pcntl_wifcontinued,pcntl_wexitstatus,pcntl_wtermsig,pcntl_wstopsig,pcntl_signal,pcntl_signal_get_handler,pcntl_signal_dispatch,pcntl_get_last_error,pcntl_strerror,pcntl_sigprocmask,pcntl_sigwaitinfo,pcntl_sigtimedwait,pcntl_exec,pcntl_getpriority,pcntl_setpriority,pcntl_async_signals,pcntl_unshare/' "$ini"
      break
    done
  done
  pkill lsphp 2>/dev/null || true
}

# ------------------------------------------------------------------ MariaDB ---
setup_mariadb() {
  step "Configuring MariaDB"
  systemctl enable --now mariadb
  ROOT_PASS="$(gen_pw 32)"; DB_PASS="$(gen_pw 32)"
  mysql -u root <<SQL
DELETE FROM mysql.global_priv WHERE User='';
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
ALTER USER 'root'@'localhost' IDENTIFIED VIA unix_socket OR mysql_native_password USING PASSWORD('$ROOT_PASS');
CREATE DATABASE IF NOT EXISTS \`panel\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'panel'@'localhost' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON \`panel\`.* TO 'panel'@'localhost';
FLUSH PRIVILEGES;
SQL
  install -d -m 0700 /root/.uberpanel
  printf '%s' "$ROOT_PASS" > /root/.uberpanel/mysql-root; chmod 600 /root/.uberpanel/mysql-root
  printf '[client]\nuser=root\npassword=%s\n' "$ROOT_PASS" > /root/.my.cnf; chmod 600 /root/.my.cnf
  mysql panel < "$INST/panel_db.sql"
}

# ---------------------------------------------------- mail / ftp / dns ---
setup_services_config() {
  step "Configuring Postfix, Dovecot, Pure-FTPd, PowerDNS, OpenDKIM"
  getent group vmail >/dev/null || groupadd -g 5000 vmail
  id vmail >/dev/null 2>&1 || useradd -g vmail -u 5000 -d /var/mail -s /usr/sbin/nologin vmail
  getent group nobody >/dev/null || groupadd nobody
  getent group olspanel >/dev/null || groupadd --system olspanel
  id olspanel >/dev/null 2>&1 || useradd --system -g olspanel -d /nonexistent -s /usr/sbin/nologin olspanel

  # Copy every template, substituting the panel DB password.
  local f rel
  while IFS= read -r -d '' f; do
    rel="${f#"$INST/move/etc/"}"
    case "$rel" in resolv.conf) continue ;; esac   # never overwrite the host resolver
    render "$f" "/etc/$rel"
  done < <(find "$INST/move/etc" -type f -print0)

  # Dovecot 2.4 (trixie) needs the new config syntax.
  local dv; dv="$(dovecot --version | cut -d' ' -f1 | cut -d- -f1)"
  if [[ "$(printf '%s\n%s\n' "2.4" "$dv" | sort -V | sed -n 1p)" == "2.4" ]]; then
    render "$INST/templates/dovecot-2.4.conf" /etc/dovecot/dovecot.conf
    sed -i "s|%version%|$dv|g" /etc/dovecot/dovecot.conf
    rm -f /etc/dovecot/dovecot-sql.conf.ext
  fi

  for f in mysql-virtual_domains.cf mysql-virtual_forwardings.cf mysql-virtual_mailboxes.cf \
           mysql-virtual_email2email.cf mysql_transport.cf mysql-virtual_unroute.cf; do
    [[ -f /etc/postfix/$f ]] && { chown root:postfix /etc/postfix/$f; chmod 640 /etc/postfix/$f; }
  done
  chmod 640 /etc/dovecot/dovecot-sql.conf.ext 2>/dev/null || true
  chmod 600 /etc/pure-ftpd/db/mysql.conf /etc/pure-ftpd/conf/mysql.conf 2>/dev/null || true
  chown pdns:pdns /etc/powerdns/pdns.conf; chmod 640 /etc/powerdns/pdns.conf
  # Debian ships a bind backend config that conflicts with gmysql-only setups.
  rm -f /etc/powerdns/pdns.d/bind.conf

  install -d -m 0700 -o vmail -g vmail /home/vmail
  install -d -o vmail -g vmail /var/mail/vhosts
  touch /home/vmail/dovecot-deliver.log; chown vmail:vmail /home/vmail/dovecot-deliver.log

  # Per-install certificates (never shared between servers).
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 -subj "/CN=$(hostname -f 2>/dev/null || hostname)" \
    -keyout /etc/dovecot/key.pem -out /etc/dovecot/cert.pem 2>/dev/null
  chmod 600 /etc/dovecot/key.pem
  install -d /etc/ssl/private
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 -subj "/CN=$(hostname -f 2>/dev/null || hostname)" \
    -keyout /etc/ssl/private/pure-ftpd.pem -out /etc/ssl/private/pure-ftpd.pem 2>/dev/null
  chmod 600 /etc/ssl/private/pure-ftpd.pem

  install -d /etc/opendkim; touch /etc/opendkim/{key.table,signing.table,TrustedHosts.table}
  [[ -f /etc/postfix/script_filter ]] && postmap /etc/postfix/script_filter
  [[ -f /etc/postfix/vmail_ssl.map ]] && postmap /etc/postfix/vmail_ssl.map
  install -d /var/spool/postfix/etc; cp -L /etc/resolv.conf /var/spool/postfix/etc/resolv.conf
  printf '%s' "$PUBLIC_IP" > /etc/pure-ftpd/conf/ForcePassiveIP

  # PowerDNS must own port 53; keep systemd-resolved (if present) but drop its stub listener.
  if systemctl is-active --quiet systemd-resolved; then
    install -d /etc/systemd/resolved.conf.d
    printf '[Resolve]\nDNSStubListener=no\n' > /etc/systemd/resolved.conf.d/uberpanel.conf
    systemctl restart systemd-resolved
    ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
  fi
}

# ------------------------------------------------------------- OpenLiteSpeed ---
setup_ols_config() {
  step "Configuring OpenLiteSpeed"
  local conf="$INST/move/conf"
  # The package starts OLS with its demo config (port 8088); stop it before replacing the config.
  systemctl stop lsws 2>/dev/null || true
  /usr/local/lsws/bin/lswsctrl stop >/dev/null 2>&1 || true
  install -d /etc/letsencrypt/live/localhost
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 -subj "/CN=$PUBLIC_IP" \
    -keyout /etc/letsencrypt/live/localhost/privkey.pem -out /etc/letsencrypt/live/localhost/fullchain.pem 2>/dev/null
  chmod 600 /etc/letsencrypt/live/localhost/privkey.pem
  cp /usr/local/lsws/conf/httpd_config.conf /usr/local/lsws/conf/httpd_config.conf.dist 2>/dev/null || true
  # The panel listener is served by gunicorn now, not by OLS.
  sed '/listener panel[[:space:]]*{/,/^[[:space:]]*}/d; /listener panel IPv6[[:space:]]*{/,/^[[:space:]]*}/d' \
    "$conf/httpd_config.conf" > /usr/local/lsws/conf/httpd_config.conf
  install -D -m 0644 "$conf/Example/vhconf.conf" /usr/local/lsws/conf/vhosts/Example/vhconf.conf
  install -D -m 0644 "$conf/mypanel/vhconf.conf" /usr/local/lsws/conf/vhosts/mypanel/vhconf.conf
  chown -R lsadm:nogroup /usr/local/lsws/conf
  rm -f /usr/local/lsws/Example/html/{index.html,phpinfo.php,upload.html,upload.php}
  # WebAdmin console: random password, port 7080 is NOT opened in the firewall.
  OLS_PASS="$(gen_pw 24)"
  local enc; enc="$(/usr/local/lsws/admin/fcgi-bin/admin_php /usr/local/lsws/admin/misc/htpasswd.php "$OLS_PASS")"
  printf 'admin:%s\n' "$enc" > /usr/local/lsws/admin/conf/htpasswd
  chown lsadm:lsadm /usr/local/lsws/admin/conf/htpasswd; chmod 600 /usr/local/lsws/admin/conf/htpasswd
  systemctl enable lsws >/dev/null 2>&1 || true
}

# --------------------------------------------------------------- the panel ---
detect_public_ip() {
  PUBLIC_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src" && !o){print $(i+1); o=1}}')" || true
  [[ -n "$PUBLIC_IP" ]] || PUBLIC_IP="$(hostname -I | awk '{print $1}')"
  if [[ "$PUBLIC_IP" =~ ^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.) ]]; then
    local ext=""
    [[ $TELEMETRY -eq 1 ]] && ext="$(curl -4 -fsS -m 8 "$STATS_URL/api/v1/ip" 2>/dev/null | tr -dc '0-9.')" || true
    [[ "$ext" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && PUBLIC_IP="$ext" \
      || warn "server is behind NAT; using private address $PUBLIC_IP (edit $PANEL_DIR/etc/ip to change)"
  fi
  echo "public IP: $PUBLIC_IP"
}

install_panel() {
  step "Installing the panel"
  install -d "$PANEL_DIR"
  rsync -a --delete --filter "-p __pycache__/" "$SRC/panel/" "$PANEL_DIR/"
  cp "$SRC/VERSION" "$PANEL_DIR/VERSION"
  install -d "$PANEL_DIR/etc" "$PANEL_DIR/3rdparty" "$PANEL_DIR/plugin"
  printf '%s' "$ROOT_PASS" > "$PANEL_DIR/etc/mysqlPassword"
  printf '%s' "debian" > "$PANEL_DIR/etc/osName"
  printf '%s' "$OS_VERSION" > "$PANEL_DIR/etc/osVersion"
  printf '%s' "$PUBLIC_IP" > "$PANEL_DIR/etc/ip"
  [[ -f "$PANEL_DIR/etc/time.zone" ]] || printf '%s' "$(cat /etc/timezone 2>/dev/null || echo UTC)" > "$PANEL_DIR/etc/time.zone"
  cp -r "$INST/move/html/." /usr/local/olspanel/ 2>/dev/null || true

  step "Creating Python environment"
  install -d "$(dirname "$VENV")"
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip wheel
  "$VENV/bin/pip" install -q -r "$PANEL_DIR/requirements.txt"

  step "Runtime configuration"
  install -d -m 0755 "$RUNTIME_DIR"
  [[ -n "$PANEL_PORT" ]] || PANEL_PORT="$(shuf -i 2000-9999 -n 1)"
  printf '%s' "$PANEL_PORT" > "$RUNTIME_DIR/port"
  printf '%s' "$PANEL_DIR" > "$RUNTIME_DIR/base_dir"
  printf '%s' "$VENV/bin/python" > "$RUNTIME_DIR/PYTHON_PATH"
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 -subj "/O=Uberpanel/CN=$PUBLIC_IP" \
    -keyout "$RUNTIME_DIR/key.pem" -out "$RUNTIME_DIR/cert.pem" 2>/dev/null
  chmod 600 "$RUNTIME_DIR/key.pem"
  umask 077; gen_pw 64 > "$RUNTIME_DIR/secret_key"; umask 022

  step "Database schema"
  MYSQL_PWD="$DB_PASS" bash "$INST/sql/database_update.sh" "$PANEL_DIR"
  mysql panel -e "UPDATE app_settings SET setting_value='$PHP_CGI' WHERE setting_key='cgi_bin'"
  (cd "$PANEL_DIR" && "$VENV/bin/python" manage.py migrate users 0005 --fake -v0 \
     && "$VENV/bin/python" manage.py migrate --noinput -v0)
  ADMIN_PASS="$(gen_pw 20)"
  (cd "$PANEL_DIR" && "$VENV/bin/python" manage.py reset_admin_password "$ADMIN_PASS" >/dev/null)

  chown -R www-data:www-data "$PANEL_DIR"
  chmod -R u=rwX,go=rX "$PANEL_DIR"
  chown root:root "$PANEL_DIR/etc/mysqlPassword"; chmod 600 "$PANEL_DIR/etc/mysqlPassword"
}

install_acme() {
  step "Installing acme.sh (official repository)"
  local tmp; tmp="$(mktemp -d)"
  curl -fsSL --retry 3 -o "$tmp/acme.tar.gz" "https://github.com/acmesh-official/acme.sh/archive/refs/tags/$ACME_VERSION.tar.gz"
  echo "$ACME_SHA256  $tmp/acme.tar.gz" | sha256sum -c --quiet -
  tar -xzf "$tmp/acme.tar.gz" -C "$tmp"
  (cd "$tmp/acme.sh-$ACME_VERSION" && ./acme.sh --install --home /root/.acme.sh --nocron --no-profile >/dev/null)
  /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt >/dev/null
  # Renewals: daily cron job installed by acme.sh itself.
  /root/.acme.sh/acme.sh --install-cronjob >/dev/null 2>&1 || true
  rm -rf "$tmp"
}

install_webapps() {
  step "Installing phpMyAdmin $PMA_VERSION and Roundcube $RC_VERSION (official releases)"
  local tmp; tmp="$(mktemp -d)"
  curl -fsSL --retry 3 -o "$tmp/pma.tar.xz" \
    "https://files.phpmyadmin.net/phpMyAdmin/$PMA_VERSION/phpMyAdmin-$PMA_VERSION-all-languages.tar.xz"
  echo "$PMA_SHA256  $tmp/pma.tar.xz" | sha256sum -c --quiet -
  curl -fsSL --retry 3 -o "$tmp/rc.tar.gz" \
    "https://github.com/roundcube/roundcubemail/releases/download/$RC_VERSION/roundcubemail-$RC_VERSION-complete.tar.gz"
  echo "$RC_SHA256  $tmp/rc.tar.gz" | sha256sum -c --quiet -

  local pma="$PANEL_DIR/3rdparty/phpmyadmin" rc="$PANEL_DIR/3rdparty/roundcube"
  rm -rf "$pma" "$rc"; install -d "$pma" "$rc"
  tar -xJf "$tmp/pma.tar.xz" -C "$pma" --strip-components=1 --no-same-owner
  tar -xzf "$tmp/rc.tar.gz" -C "$rc" --strip-components=1 --no-same-owner
  rm -rf "$pma/setup" "$rc/installer"
  cp -r "$INST/3rdparty/phpmyadmin/." "$pma/"
  cp -r "$INST/3rdparty/roundcube/." "$rc/"
  sed -i "s|%blowfish_secret%|$(gen_pw 32)|" "$pma/config.inc.php"
  sed -i "s|%des_key%|$(gen_pw 24)|" "$rc/config/config.inc.php"
  install -d -m 0770 "$pma/tmp"
  # Roundcube keeps its SQLite DB in <panel>/etc/rcube.db (see its config.inc.php).
  rm -f "$PANEL_DIR/etc/rcube.db"
  sqlite3 "$PANEL_DIR/etc/rcube.db" < "$rc/SQL/sqlite.initial.sql" 2>/dev/null \
    || php -r '$d=new PDO("sqlite:'"$PANEL_DIR"'/etc/rcube.db");$d->exec(file_get_contents("'"$rc"'/SQL/sqlite.initial.sql"));'
  chmod 666 "$PANEL_DIR/etc/rcube.db"

  rm -rf "$PANEL_DIR/3rdparty/olsapp"
  cp -r "$INST/3rdparty/olsapp" "$PANEL_DIR/3rdparty/olsapp"
  install -m 0644 "$INST/3rdparty/sso_client.php" "$PANEL_DIR/3rdparty/sso_client.php"
  for app in phpmyadmin roundcube; do
    local cf="$PANEL_DIR/3rdparty/$app/plugin_$app.conf"
    [[ -f "$cf" ]] && cp "$cf" "$PANEL_DIR/plugin/$app.conf"
    [[ -f "$PANEL_DIR/3rdparty/$app/plugin_icon.png" ]] && install -D -m 0644 "$PANEL_DIR/3rdparty/$app/plugin_icon.png" "$PANEL_DIR/media/icon/$app.png"
  done
  cat > "$PANEL_DIR/plugin/olsapp.conf" <<'EOF'
name=Olsapp
service=both
url=/3rdparty/olsapp/index.php
header[HTTP_AUTOLOGINUSER]=%dbusername%
header[HTTP_AUTOLOGINPASS]=%dbuserpass%
user=root
group=root
features=olsapp
icon=/media/icon/olsapp.png
sorder=99
display_hide = true
EOF
  chown -R www-data:www-data "$PANEL_DIR/3rdparty" "$PANEL_DIR/plugin" "$PANEL_DIR/media"
  chown -R olspanel:olspanel "$PANEL_DIR/3rdparty/olsapp"
  rm -rf "$tmp"
}

# ---------------------------------------------------------- system wiring ---
install_system() {
  step "Installing services, CLI and cron jobs"
  install -m 0644 "$INST/systemd/cp.service" /etc/systemd/system/cp.service
  install -m 0755 "$SRC/panel/scripts/userlimit" /usr/local/bin/userlimit
  install -m 0755 "$SRC/panel/scripts/node-launcher" /usr/local/bin/node-launcher
  install -m 0644 "$SRC/panel/scripts/olnode.service" /etc/systemd/system/olnode.service
  install -m 0644 "$INST/systemd/uberpanel-update.service" /etc/systemd/system/
  install -m 0644 "$INST/systemd/uberpanel-update.timer" /etc/systemd/system/
  install -m 0644 "$INST/systemd/uberpanel-telemetry.service" /etc/systemd/system/
  install -m 0644 "$INST/systemd/uberpanel-telemetry.timer" /etc/systemd/system/
  install -m 0755 "$INST/bin/uberpanel-update" /usr/local/sbin/uberpanel-update
  install -m 0755 "$INST/bin/uberpanel-telemetry" /usr/local/sbin/uberpanel-telemetry
  install -m 0755 "$INST/bin/uberpanel" /usr/local/bin/uberpanel
  ln -sf /usr/local/bin/uberpanel /usr/local/bin/olspanel        # upstream name used by panel code
  install -m 0755 "$INST/bin/install_cp_plugin" /usr/local/bin/install_cp_plugin
  install -m 0644 "$INST/bin/motd.sh" /etc/profile.d/uberpanel.sh

  install -d -m 0755 "$UBER_ETC"
  install -m 0644 "$INST/keys/allowed_signers" "$UBER_ETC/allowed_signers"
  local channel=stable; [[ "$VERSION" == *-* ]] && channel=prerelease
  cat > "$UBER_ETC/update.conf" <<EOF
# Uberpanel updater configuration (see: uberpanel-update --help)
REPO=UberPanel/uberpanel
CHANNEL=$channel
AUTO_UPDATE=1
EOF
  [[ -f "$UBER_ETC/install_id" ]] || cat /proc/sys/kernel/random/uuid > "$UBER_ETC/install_id"
  cat > "$UBER_ETC/telemetry.conf" <<EOF
# Anonymous usage statistics: install id, panel version, Debian version, CPU
# count, RAM, number of sites and users. No IPs, hostnames or domains are sent.
# Set TELEMETRY=0 to disable.
TELEMETRY=$TELEMETRY
URL=$STATS_URL/api/v1/ping
EOF

  cat > /etc/cron.d/uberpanel <<'EOF'
# Uberpanel scheduled jobs
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
0 * * * *   root /usr/local/bin/uberpanel --backup --hour >/dev/null 2>&1
5 0 * * *   root /usr/local/bin/uberpanel --backup --day >/dev/null 2>&1
10 0 * * 0  root /usr/local/bin/uberpanel --backup --week >/dev/null 2>&1
15 0 1 * *  root /usr/local/bin/uberpanel --backup --month >/dev/null 2>&1
0 */3 * * * root /usr/local/bin/uberpanel --limit-check >/dev/null 2>&1
* * * * *   root /usr/local/bin/uberpanel --fail2ban >/dev/null 2>&1
*/3 * * * * root /usr/local/sbin/uberpanel-htaccess-watch >/dev/null 2>&1
EOF
  install -m 0755 "$INST/bin/uberpanel-htaccess-watch" /usr/local/sbin/uberpanel-htaccess-watch

  systemctl daemon-reload
  systemctl enable cp olnode uberpanel-update.timer >/dev/null
  if [[ $TELEMETRY -eq 1 ]]; then systemctl enable uberpanel-telemetry.timer >/dev/null; fi
}

setup_firewall() {
  step "Configuring firewall (ufw)"
  local ssh_port; ssh_port="$(sshd -T 2>/dev/null | awk '/^port /&&!o{print $2; o=1}')" || true; ssh_port="${ssh_port:-22}"
  ufw --force reset >/dev/null
  ufw default deny incoming >/dev/null; ufw default allow outgoing >/dev/null
  local p
  for p in "$ssh_port" 21 25 53 80 443 110 143 465 587 993 995 "$PANEL_PORT"; do ufw allow "$p/tcp" >/dev/null; done
  ufw allow 53/udp >/dev/null; ufw allow 443/udp >/dev/null
  ufw allow 40110:40210/tcp >/dev/null    # Pure-FTPd passive range
  ufw --force enable >/dev/null
  ufw status verbose | sed -n '1,4p' || true
}

setup_swap() {
  step "Swap"
  local ram swap; ram=$(free -m | awk '/^Mem:/{print $2}'); swap=$(free -m | awk '/^Swap:/{print $2}')
  if (( swap > 0 )); then echo "swap already present (${swap} MB)"; return; fi
  local size=$(( ram > 2048 ? 2048 : ram ))
  fallocate -l "${size}M" /uberpanel.swap 2>/dev/null || dd if=/dev/zero of=/uberpanel.swap bs=1M count="$size" status=none
  chmod 600 /uberpanel.swap; mkswap /uberpanel.swap >/dev/null; swapon /uberpanel.swap
  grep -q '^/uberpanel.swap' /etc/fstab || echo '/uberpanel.swap none swap sw 0 0' >> /etc/fstab
  printf 'vm.swappiness=10\n' > /etc/sysctl.d/90-uberpanel.conf; sysctl -q -p /etc/sysctl.d/90-uberpanel.conf
}

start_services() {
  step "Starting services"
  local s
  for s in mariadb pdns postfix dovecot pure-ftpd-mysql opendkim lsws cp; do
    systemctl restart "$s" || warn "$s failed to start — see: journalctl -u $s"
  done
  systemctl start uberpanel-update.timer
  local i
  for i in $(seq 1 30); do
    curl -fsk -o /dev/null "https://127.0.0.1:$PANEL_PORT/login/" && return 0
    sleep 2
  done
  warn "panel did not answer on https://127.0.0.1:$PANEL_PORT/login/ — see journalctl -u cp"
}

finish() {
  step "Done"
  [[ $TELEMETRY -eq 1 ]] && { /usr/local/sbin/uberpanel-telemetry install >/dev/null 2>&1 || true; }
  umask 077
  cat > /root/uberpanel-credentials.txt <<EOF
Uberpanel $VERSION — installed $(date -u +%Y-%m-%dT%H:%MZ)
Panel URL:      https://$PUBLIC_IP:$PANEL_PORT
Panel user:     admin
Panel password: $ADMIN_PASS
MariaDB root:   $ROOT_PASS   (also in /root/.my.cnf)
OLS WebAdmin:   admin / $OLS_PASS   (port 7080, closed in the firewall; use an SSH tunnel)
EOF
  umask 022
  printf '\n\033[1;32mUberpanel %s is installed.\033[0m\n\n' "$VERSION"
  printf '  Panel:    https://%s:%s\n  User:     admin\n  Password: %s\n\n' "$PUBLIC_IP" "$PANEL_PORT" "$ADMIN_PASS"
  printf '  All credentials were saved to /root/uberpanel-credentials.txt (root only).\n'
  printf '  The certificate is self-signed until you issue one from the panel.\n'
  [[ $TELEMETRY -eq 1 ]] && printf '  Anonymous usage stats are on; disable with: sed -i s/TELEMETRY=1/TELEMETRY=0/ %s/telemetry.conf\n' "$UBER_ETC"
  echo
}

main() {
  preflight
  install_packages
  detect_public_ip
  install_litespeed
  setup_mariadb
  setup_services_config
  setup_ols_config
  install_panel
  install_acme
  install_webapps
  install_system
  setup_firewall
  setup_swap
  start_services
  finish
}
main
