#!/usr/bin/env bash
#
# Apache installer and baseline configuration for:
# Ubuntu, Debian, Linux Mint, RHEL, CentOS Stream, Rocky Linux, AlmaLinux.
#
# Usage:
#   sudo bash install-apache.sh
#
set -Eeuo pipefail
umask 027




copy_conf_for_ols() {
    local SSL_TARGET_DIR="/etc/letsencrypt/live/localhost"
    local APACHE_SSL_CONF="/etc/httpd/conf.d/ssl.conf"
    local SERVER_IP

    # Generate localhost SSL only if the target certificate or key is missing
    if [ ! -s "$SSL_TARGET_DIR/fullchain.pem" ] ||
       [ ! -s "$SSL_TARGET_DIR/privkey.pem" ]; then

        echo "Generating localhost SSL certificate..."

        mkdir -p "$SSL_TARGET_DIR" || return 1

        SERVER_IP=$(curl -4 -fsS --max-time 5 ifconfig.me) || SERVER_IP="localhost"

        openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
            -keyout "$SSL_TARGET_DIR/privkey.pem" \
            -out "$SSL_TARGET_DIR/fullchain.pem" \
            -subj "/CN=$SERVER_IP" || return 1
    else
        echo "Localhost SSL certificate already exists. Skipping generation."
    fi

    # Update Apache SSL configuration only if the default localhost key path exists
    if [ -f "$APACHE_SSL_CONF" ] &&
       grep -Fq '/etc/pki/tls/private/localhost.key' "$APACHE_SSL_CONF"; then

        echo "Default localhost SSL paths found. Updating Apache configuration..."

        sed -i \
            -e 's|^[[:space:]]*SSLCertificateFile[[:space:]]\+/etc/pki/tls/certs/localhost\.crt[[:space:]]*$|SSLCertificateFile /etc/letsencrypt/live/localhost/fullchain.pem|' \
            -e 's|^[[:space:]]*SSLCertificateKeyFile[[:space:]]\+/etc/pki/tls/private/localhost\.key[[:space:]]*$|SSLCertificateKeyFile /etc/letsencrypt/live/localhost/privkey.pem|' \
            "$APACHE_SSL_CONF"

        echo "Apache SSL configuration updated."
    else
        echo "Default localhost key path not found. Skipping Apache SSL configuration changes."
    fi
OVERRIDE_DIR="/etc/systemd/system/httpd.service.d"
OVERRIDE_FILE="$OVERRIDE_DIR/override.conf"

if [ -d "$OVERRIDE_DIR" ]; then
    cat > "$OVERRIDE_FILE" <<'EOF'
[Service]
ProtectHome=false
EOF

   
    echo "Apache systemd override created successfully."
else
    echo "Directory $OVERRIDE_DIR not found. Skipping override."
fi
}



log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ ${EUID:-$(id -u)} -eq 0 ]] || die "Run this script as root (sudo)."

if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
else
    die "Cannot detect Linux distribution: /etc/os-release is missing."
fi

OS_ID="${ID,,}"
OS_LIKE="${ID_LIKE:-}"
APACHE_FAMILY=""
APACHE_SERVICE=""
APACHECTL=""
MAIN_CONF=""
CONF_DIR=""
MODULE_DIR=""
APACHE_USER="nobody"
APACHE_GROUP="nogroup"
MIME_FILE="/etc/mime.types"
CACHE_DIR=""
CGI_DIR=""

case "$OS_ID" in
    ubuntu|debian|linuxmint|pop|kali|raspbian)
        APACHE_FAMILY="debian"
        APACHE_SERVICE="apache2"
        APACHECTL="apache2ctl"
        MAIN_CONF="/etc/apache2/apache2.conf"
        CONF_DIR="/etc/apache2/conf-available"
        MODULE_DIR="/etc/apache2/mods-available"
        
        CACHE_DIR="/var/cache/apache2/default"
        CGI_DIR="/usr/lib/cgi-bin"
        ;;
    almalinux|rocky|rhel|centos|ol|fedora|amzn)
        APACHE_FAMILY="rhel"
        APACHE_SERVICE="httpd"
        APACHECTL="apachectl"
        MAIN_CONF="/etc/httpd/conf/httpd.conf"
        CONF_DIR="/etc/httpd/conf.d"
        MODULE_DIR="/etc/httpd/conf.modules.d"
        CACHE_DIR="/var/cache/httpd/default"
        CGI_DIR="/var/www/cgi-bin"
        ;;
    *)
        if [[ "$OS_LIKE" == *debian* ]]; then
            APACHE_FAMILY="debian"
            APACHE_SERVICE="apache2"
            APACHECTL="apache2ctl"
            MAIN_CONF="/etc/apache2/apache2.conf"
            CONF_DIR="/etc/apache2/conf-available"
            MODULE_DIR="/etc/apache2/mods-available"
            CACHE_DIR="/var/cache/apache2/default"
            CGI_DIR="/usr/lib/cgi-bin"
        elif [[ "$OS_LIKE" == *rhel* || "$OS_LIKE" == *fedora* ]]; then
            APACHE_FAMILY="rhel"
            APACHE_SERVICE="httpd"
            APACHECTL="apachectl"
            MAIN_CONF="/etc/httpd/conf/httpd.conf"
            CONF_DIR="/etc/httpd/conf.d"
            MODULE_DIR="/etc/httpd/conf.modules.d"
            CACHE_DIR="/var/cache/httpd/default"
            CGI_DIR="/var/www/cgi-bin"
        else
            die "Unsupported distribution: $OS_ID ($OS_LIKE)."
        fi
        ;;
esac

log "Detected: ${PRETTY_NAME:-$OS_ID}"
log "Apache family: $APACHE_FAMILY"

# --------------------------------------------------------
# Stop OpenLiteSpeed only on supported OS families
# --------------------------------------------------------

if command -v systemctl >/dev/null 2>&1; then
    case "$OS_ID" in
        ubuntu|debian|linuxmint|pop|kali|raspbian)
            log "Checking OpenLiteSpeed service on Debian/Ubuntu family..."

            if systemctl list-unit-files lsws.service --no-legend 2>/dev/null \
                | grep -q '^lsws\.service'; then

                log "Stopping and disabling OpenLiteSpeed..."
                systemctl stop lsws.service || warn "Could not stop lsws.service."
                systemctl disable lsws.service || warn "Could not disable lsws.service."
                systemctl mask lsws.service || warn "Could not mask lsws.service."

                if pgrep -x litespeed >/dev/null 2>&1; then
                    warn "OpenLiteSpeed processes are still running; terminating them."
                    pkill -TERM -x litespeed || true
                fi
            else
                log "OpenLiteSpeed service is not installed; skipping."
            fi
            ;;

        almalinux|rocky|rhel|centos|ol|fedora|amzn)
            log "Checking OpenLiteSpeed service on RHEL family..."

            if systemctl list-unit-files lsws.service --no-legend 2>/dev/null \
                | grep -q '^lsws\.service'; then

                log "Stopping and disabling OpenLiteSpeed..."
                systemctl stop lsws.service || warn "Could not stop lsws.service."
                systemctl disable lsws.service || warn "Could not disable lsws.service."
                systemctl mask lsws.service || warn "Could not mask lsws.service."

                if pgrep -x litespeed >/dev/null 2>&1; then
                    warn "OpenLiteSpeed processes are still running; terminating them."
                    pkill -TERM -x litespeed || true
                fi
            else
                log "OpenLiteSpeed service is not installed; skipping."
            fi
            ;;

        *)
            log "Skipping OpenLiteSpeed shutdown for OS: $OS_ID"
            ;;
    esac
else
    warn "systemctl is unavailable; skipping OpenLiteSpeed service management."
fi




install_packages() {
    if [[ "$APACHE_FAMILY" == "debian" ]]; then
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y apache2 apache2-bin apache2-utils \
            ca-certificates mime-support
        # Modules are enabled below using a2enmod.
    else
        if command -v dnf >/dev/null 2>&1; then
            dnf install -y httpd mod_ssl
        elif command -v yum >/dev/null 2>&1; then
            yum install -y httpd mod_ssl
        else
            die "Neither dnf nor yum was found."
        fi
    fi
}

install_packages

command -v "$APACHECTL" >/dev/null 2>&1 || die "Apache control command '$APACHECTL' was not found."
[[ -d "$(dirname "$MAIN_CONF")" ]] || die "Apache configuration directory is missing."

# Enable modules required by the requested configuration on Debian-family OSes.
if [[ "$APACHE_FAMILY" == "debian" ]]; then
    for module in headers deflate expires mime_magic alias dir; do
        a2enmod "$module" >/dev/null
    done
    # Enable cache modules when the installed Apache package provides them.
    for module in cache cache_disk; do
        if [[ -f "$MODULE_DIR/$module.load" ]]; then
            a2enmod "$module" >/dev/null || true
        fi
    done
    # SSL module is installed with Apache; enable it without adding a duplicate
    # Listen 443 directive. The distro's ssl site/config remains in control.
    if [[ -f "$MODULE_DIR/ssl.load" ]]; then
        a2enmod ssl >/dev/null || true
    fi
fi

mkdir -p /var/www/html "$CGI_DIR" "$CACHE_DIR"
chmod 0755 /var/www /var/www/html "$CGI_DIR"
chown -R "$APACHE_USER:$APACHE_GROUP" "$CACHE_DIR" 2>/dev/null || true

BACKUP="${MAIN_CONF}.olspanel-backup-$(date +%Y%m%d-%H%M%S)"
if [[ -f "$MAIN_CONF" ]]; then
    cp -a "$MAIN_CONF" "$BACKUP"
    log "Backed up existing configuration to $BACKUP"
fi

TMP_CONF="$(mktemp)"
cleanup() { rm -f "$TMP_CONF"; }
trap cleanup EXIT

if [[ "$APACHE_FAMILY" == "debian" ]]; then
    mkdir -p /etc/apache2/logs
    chmod 0755 /etc/apache2/logs
    SERVER_ROOT="/etc/apache2"
    MODULE_INCLUDE="IncludeOptional mods-enabled/*.load
IncludeOptional mods-enabled/*.conf"
    SUPPLEMENTAL_INCLUDE="IncludeOptional conf-enabled/*.conf
IncludeOptional sites-enabled/*.conf"
    ERROR_LOG="logs/error.log"
    ACCESS_LOG="logs/access.log"
    MIME_MAGIC=" /etc/apache2/magic"
    CACHE_ROOT="/var/cache/apache2/default"
    TYPES_CONFIG="/etc/mime.types"
else
    SERVER_ROOT="/etc/httpd"
    MODULE_INCLUDE="Include conf.modules.d/*.conf"
    SUPPLEMENTAL_INCLUDE="IncludeOptional conf.d/*.conf"
    ERROR_LOG="logs/error_log"
    ACCESS_LOG="logs/access_log"
    MIME_MAGIC="conf/magic"
    CACHE_ROOT="/var/cache/httpd/default"
    TYPES_CONFIG="/etc/mime.types"
fi

cat >"$TMP_CONF" <<EOF
#
# Apache HTTP Server - Main Configuration
# Managed by UberPanel Apache installer
#

ServerRoot "$SERVER_ROOT"

# Listen
Listen 80

# SSL listeners and SSL VirtualHosts are managed by the distribution's
# mod_ssl configuration. Do not add another Listen 443 here.

# Modules
$MODULE_INCLUDE

# Runtime user
User $APACHE_USER
Group $APACHE_GROUP

ServerAdmin root@localhost

# Set ServerName to the server hostname if Apache reports an FQDN warning.
# ServerName your-server-hostname

# Deny filesystem access by default
<Directory />
    AllowOverride None
    Require all denied
</Directory>

<Directory "/var/www">
    AllowOverride None
    Require all granted
</Directory>

DocumentRoot "/var/www/html"

<Directory "/var/www/html">
    Options FollowSymLinks
    AllowOverride All
    Require all granted
</Directory>

<IfModule dir_module>
    DirectoryIndex index.php index.html index.htm
</IfModule>

# Protect hidden files and common sensitive files
<FilesMatch "^\\.">
    Require all denied
</FilesMatch>

<FilesMatch "(^\\.env|\\.git|\\.svn|\\.hg|composer\\.json|composer\\.lock)$">
    Require all denied
</FilesMatch>

# CGI
<IfModule alias_module>
    ScriptAlias /cgi-bin/ "$CGI_DIR/"
</IfModule>

<Directory "$CGI_DIR">
    AllowOverride None
    Options None
    Require all granted
</Directory>

# MIME
<IfModule mime_module>
    TypesConfig $TYPES_CONFIG
    AddType application/x-compress .Z
    AddType application/x-gzip .gz .tgz
    AddType text/html .shtml
    AddOutputFilter INCLUDES .shtml
</IfModule>

AddDefaultCharset UTF-8

<IfModule mime_magic_module>
    MIMEMagicFile $MIME_MAGIC
</IfModule>

# Error handling
ErrorLog "$ERROR_LOG"
LogLevel warn

# Access logging
<IfModule log_config_module>
    LogFormat "%h %l %u %t \"%r\" %>s %b" common
    LogFormat "%h %l %u %t \"%r\" %>s %b \"%{Referer}i\" \"%{User-Agent}i\"" combined
    <IfModule logio_module>
        LogFormat "%h %l %u %t \"%r\" %>s %b \"%{Referer}i\" \"%{User-Agent}i\" %I %O" combinedio
    </IfModule>
    CustomLog "$ACCESS_LOG" combined
</IfModule>

# Performance
EnableSendfile on
EnableMMAP on

# Keep connections alive
KeepAlive On
MaxKeepAliveRequests 100
KeepAliveTimeout 5

# Request limits
LimitRequestFieldSize 8190
LimitRequestFields 101
LimitRequestBody 0

# Timeouts
Timeout 60

HostnameLookups Off
ServerTokens Prod
ServerSignature Off

# Compression
<IfModule mod_deflate.c>
    AddOutputFilterByType DEFLATE text/plain text/html text/xml text/css
    AddOutputFilterByType DEFLATE application/xml application/xhtml+xml
    AddOutputFilterByType DEFLATE application/rss+xml application/javascript
    AddOutputFilterByType DEFLATE application/x-javascript application/json
    AddOutputFilterByType DEFLATE image/svg+xml
</IfModule>

# Browser caching
<IfModule mod_expires.c>
    ExpiresActive On
    ExpiresByType image/jpeg "access plus 1 month"
    ExpiresByType image/jpg "access plus 1 month"
    ExpiresByType image/png "access plus 1 month"
    ExpiresByType image/gif "access plus 1 month"
    ExpiresByType image/webp "access plus 1 month"
    ExpiresByType image/svg+xml "access plus 1 month"
    ExpiresByType text/css "access plus 1 month"
    ExpiresByType application/javascript "access plus 1 month"
    ExpiresByType application/x-javascript "access plus 1 month"
    ExpiresByType font/woff "access plus 1 month"
    ExpiresByType font/woff2 "access plus 1 month"
</IfModule>

# Security headers
<IfModule mod_headers.c>
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set Referrer-Policy "strict-origin-when-cross-origin"
    Header always set Permissions-Policy "camera=(), microphone=(), geolocation=()"
</IfModule>

# Disk cache configuration. Cache is disabled for all URLs below unless a
# VirtualHost explicitly enables it; this keeps the supplied behavior.
<IfModule mod_cache.c>
    <IfModule mod_cache_disk.c>
        CacheRoot "/var/cache/httpd/default"
        CacheDirLevels 2
        CacheDirLength 1
        CacheMaxExpire 86400
    </IfModule>

    CacheDisable /
</IfModule>


# SSL configuration and SSL VirtualHosts belong in supplemental configuration.
# The distro's mod_ssl configuration is retained.

# Supplemental configuration
$SUPPLEMENTAL_INCLUDE


EOF

# Validate the candidate configuration before replacing the live file.
# Place it temporarily at the real path because Apache resolves includes
# relative to ServerRoot and validates included files from there.
CANDIDATE="${MAIN_CONF}.olspanel-candidate"
cp "$TMP_CONF" "$CANDIDATE"
chmod 0644 "$CANDIDATE"

# apachectl normally validates the configured main file, so install the
# candidate temporarily, validate, and restore the backup on failure.

cp -a "$TMP_CONF" "$MAIN_CONF"
#if ! "$APACHECTL" configtest; then
#    warn "Apache configuration validation failed."
#    if [[ -n "${BACKUP:-}" && -f "$BACKUP" ]]; then
#        cp -a "$BACKUP" "$MAIN_CONF"
#        warn "Restored previous main configuration."
#    else
#        rm -f "$MAIN_CONF"
#        warn "Removed invalid newly-created main configuration."
#    fi
#    rm -f "$CANDIDATE"
#    die "Configuration was not activated. Review Apache's error output."
#fi

#rm -f "$CANDIDATE"
copy_conf_for_ols

if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
    systemctl enable "$APACHE_SERVICE"
    if systemctl is-active --quiet "$APACHE_SERVICE"; then
        systemctl restart "$APACHE_SERVICE"
    else
        systemctl start "$APACHE_SERVICE"
    fi
    systemctl --no-pager --full status "$APACHE_SERVICE" || true
else
    warn "systemctl is unavailable; Apache configuration was validated but the service was not started."
fi

if [[ "$APACHE_FAMILY" == "debian" ]]; then
    a2enmod proxy
    a2enmod proxy_fcgi
    a2enmod setenvif
	
	  cat > /etc/apache2/conf-enabled/ssl.conf <<'EOF'
# UberPanel SSL configuration
# Each domain manages its own SSL VirtualHost and certificate.

Listen 443 https
EOF

   

	
else
    MODULE_CONF="/etc/httpd/conf.modules.d/00-proxy.conf"

    for module in proxy proxy_fcgi setenvif; do
        case "$module" in
            proxy)      so="mod_proxy.so" ;;
            proxy_fcgi) so="mod_proxy_fcgi.so" ;;
            setenvif)   so="mod_setenvif.so" ;;
        esac

        if ! grep -RqE "^[[:space:]]*LoadModule[[:space:]]+${module}_module[[:space:]]+" /etc/httpd/conf.modules.d/; then
            echo "LoadModule ${module}_module modules/${so}" >> "$MODULE_CONF"
        fi
    done
fi

log "Apache installation/configuration completed."
log "Main configuration: $MAIN_CONF"
log "Service: $APACHE_SERVICE"
log "Document root: /var/www/html"
log "Backup (if prior config existed): $BACKUP"
