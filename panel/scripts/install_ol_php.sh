#!/bin/bash

set -u

REPO_SCRIPT="$(cd "$(dirname "$0")" && pwd)/litespeed-repo.sh"

PHP_VERSIONS=(
    "74"
    "80"
    "81"
    "82"
    "83"
    "84"
    "85"
)


if [ -f /etc/os-release ]; then
    . /etc/os-release

    OS_MAJOR="${VERSION_ID%%.*}"

    if [[ "${ID,,}" == "ubuntu" ]] &&
       [[ "$OS_MAJOR" =~ ^[0-9]+$ ]] &&
       (( OS_MAJOR >= 26 )); then

        PHP_VERSIONS=(
            "81"
            "82"
            "83"
            "84"
            "85"
        )

        echo "Ubuntu ${VERSION_ID} detected: skipping PHP 7.4 and 8.0."

    elif [[ "${ID,,}" == "debian" ]] &&
         [[ "$OS_MAJOR" =~ ^[0-9]+$ ]] &&
         (( OS_MAJOR >= 13 )); then

        PHP_VERSIONS=(
            "81"
            "82"
            "83"
            "84"
            "85"
        )

        echo "Debian ${VERSION_ID} detected: skipping PHP 7.4 and 8.0."

    elif [[ "${ID,,}" == "almalinux" ]] &&
         [[ "$OS_MAJOR" =~ ^[0-9]+$ ]] &&
         (( OS_MAJOR >= 10 )); then

        PHP_VERSIONS=(
            "81"
            "82"
            "83"
            "84"
            "85"
        )

        echo "AlmaLinux ${VERSION_ID} detected: skipping PHP 7.4 and 8.0."
    fi
fi

echo "=================================================="
echo " UberPanel PHP Multi-Version Installer"
echo "=================================================="


# --------------------------------------------------
# 0. Detect UberPanel project directory
# --------------------------------------------------

HOME_PATH_FILE="/etc/olspanel/base_dir"

if [ -f "$HOME_PATH_FILE" ]; then
    PROJECT_DIR="$(cat "$HOME_PATH_FILE")"
else
    PROJECT_DIR="/usr/local/lsws/Example/html/mypanel"
fi

echo
echo "UberPanel Project Directory:"
echo "$PROJECT_DIR"


# --------------------------------------------------
# 0.1 Get MySQL socket
# --------------------------------------------------

MYSQL_PASS_FILE="$PROJECT_DIR/etc/mysqlPassword"

SockPath=""

if [ -f "$MYSQL_PASS_FILE" ]; then

    MYSQL_PASSWORD="$(cat "$MYSQL_PASS_FILE")"

    if [ -n "$MYSQL_PASSWORD" ] && command -v mysql >/dev/null 2>&1; then

        SockPath="$(mysql \
            -u root \
            -p"$MYSQL_PASSWORD" \
            -e "SHOW VARIABLES LIKE 'socket';" 2>/dev/null \
            | awk 'NR==2 {print $2}')"

    fi

fi

if [ -n "$SockPath" ]; then
    echo "MySQL socket: $SockPath"
else
    echo "WARNING: MySQL socket could not be detected."
fi


# --------------------------------------------------
# 1. Install repository
# --------------------------------------------------

echo
echo "[1/4] Installing LiteSpeed repository..."

if bash "$REPO_SCRIPT"; then
    echo "Repository installed successfully."
else
    echo "WARNING: Repository installation returned an error."
    echo "Continuing anyway..."
fi


# --------------------------------------------------
# 2. Detect package manager
# --------------------------------------------------

if command -v dnf >/dev/null 2>&1; then
    PKG_MANAGER="dnf"
elif command -v apt-get >/dev/null 2>&1; then
    PKG_MANAGER="apt"
else
    echo "ERROR: Neither dnf nor apt-get was found."
    exit 1
fi

echo
echo "Detected package manager: $PKG_MANAGER"


# --------------------------------------------------
# 3. Install all PHP versions
# --------------------------------------------------

echo
echo "[2/4] Installing PHP versions..."

for VERSION in "${PHP_VERSIONS[@]}"; do

    PHP_DOT_VERSION="${VERSION:0:1}.${VERSION:1}"
    PHP_PACKAGE="ol-php${VERSION}"

    echo
    echo "--------------------------------------------------"
    echo "Installing PHP ${PHP_DOT_VERSION}"
    echo "Package prefix: ${PHP_PACKAGE}"
    echo "--------------------------------------------------"

    if [ "$PKG_MANAGER" = "dnf" ]; then

        PACKAGES=$(dnf repoquery \
            --qf '%{name}' \
            "${PHP_PACKAGE}*" 2>/dev/null \
            | sort -u)

        if [ -z "$PACKAGES" ]; then
            echo "WARNING: No packages found for PHP ${PHP_DOT_VERSION}"
            echo "Skipping..."
            continue
        fi

        echo "Packages found:"
        echo "$PACKAGES"

        if dnf install -y $PACKAGES; then
            echo "PHP ${PHP_DOT_VERSION} installed successfully."
        else
            echo "WARNING: PHP ${PHP_DOT_VERSION} installation failed."
            echo "Skipping and continuing..."
            continue
        fi

    else

        PACKAGES=$(apt-cache pkgnames "${PHP_PACKAGE}" 2>/dev/null \
            | sort -u)

        if [ -z "$PACKAGES" ]; then
            echo "WARNING: No packages found for PHP ${PHP_DOT_VERSION}"
            echo "Skipping..."
            continue
        fi

        echo "Packages found:"
        echo "$PACKAGES"

        if apt-get install -y $PACKAGES; then
            echo "PHP ${PHP_DOT_VERSION} installed successfully."
        else
            echo "WARNING: PHP ${PHP_DOT_VERSION} installation failed."
            echo "Skipping and continuing..."
            continue
        fi

    fi

done


# --------------------------------------------------
# 4. Apply PHP configuration + FPM
# --------------------------------------------------

echo
echo "[3/4] Configuring and starting PHP-FPM services..."

for VERSION in "${PHP_VERSIONS[@]}"; do

    PHP_DOT_VERSION="${VERSION:0:1}.${VERSION:1}"

    PHP_ROOT="/opt/olspanel/ol-php${VERSION}/root"
    PHP_FPM="${PHP_ROOT}/sbin/php-fpm"
    PHP_FPM_CONF="${PHP_ROOT}/etc/php-fpm.conf"
    SERVICE="ol-php${VERSION}-fpm"

    echo
    echo "--------------------------------------------------"
    echo "PHP ${PHP_DOT_VERSION}"
    echo "--------------------------------------------------"

    # ------------------------------------------------
    # Check PHP installation
    # ------------------------------------------------

    if [ ! -x "$PHP_FPM" ]; then
        echo "WARNING: PHP-FPM binary not found:"
        echo "  $PHP_FPM"
        echo "Skipping..."
        continue
    fi

    if [ ! -f "$PHP_FPM_CONF" ]; then
        echo "WARNING: PHP-FPM configuration not found:"
        echo "  $PHP_FPM_CONF"
        echo "Skipping..."
        continue
    fi


    # ------------------------------------------------
    # Find PHP ini
    # ------------------------------------------------

    INI_FILE=""

    if [ -f "$PHP_ROOT/etc/php.ini" ]; then
        INI_FILE="$PHP_ROOT/etc/php.ini"
    elif [ -f "$PHP_ROOT/etc/php.ini-production" ]; then
        INI_FILE="$PHP_ROOT/etc/php.ini-production"
    fi

    if [ -z "$INI_FILE" ]; then
        echo "WARNING: PHP ini file not found for PHP ${PHP_DOT_VERSION}"
    else

        echo "Using PHP ini:"
        echo "  $INI_FILE"

        # ------------------------------------------------
        # Apply upload/post limits
        # ------------------------------------------------

        sed -i \
            's/^upload_max_filesize\s*=.*/upload_max_filesize = 80M/' \
            "$INI_FILE" || true

        sed -i \
            's/^post_max_size\s*=.*/post_max_size = 80M/' \
            "$INI_FILE" || true

          sudo sed -i 's/^disable_functions\s*=.*/disable_functions = pcntl_alarm,pcntl_fork,pcntl_waitpid,pcntl_wait,pcntl_wifexited,pcntl_wifstopped,pcntl_wifsignaled,pcntl_wifcontinued,pcntl_wexitstatus,pcntl_wtermsig,pcntl_wstopsig,pcntl_signal,pcntl_signal_get_handler,pcntl_signal_dispatch,pcntl_get_last_error,pcntl_strerror,pcntl_sigprocmask,pcntl_sigwaitinfo,pcntl_sigtimedwait,pcntl_exec,pcntl_getpriority,pcntl_setpriority,pcntl_async_signals,pcntl_unshare/' "$INI_FILE"
       
        # ------------------------------------------------
        # mysqli.default_socket
        # ------------------------------------------------

        # ------------------------------------------------
# MySQL socket settings
# ------------------------------------------------

if [ -n "$SockPath" ]; then

    if grep -qE "^[;[:space:]]*mysqli\.default_socket[[:space:]]*=" "$INI_FILE"; then
        sed -i \
            "s#^[;[:space:]]*mysqli\.default_socket[[:space:]]*=.*#mysqli.default_socket = $SockPath#" \
            "$INI_FILE"
    else
        echo "mysqli.default_socket = $SockPath" >> "$INI_FILE"
    fi

    if grep -qE "^[;[:space:]]*pdo_mysql\.default_socket[[:space:]]*=" "$INI_FILE"; then
        sed -i \
            "s#^[;[:space:]]*pdo_mysql\.default_socket[[:space:]]*=.*#pdo_mysql.default_socket = $SockPath#" \
            "$INI_FILE"
    else
        echo "pdo_mysql.default_socket = $SockPath" >> "$INI_FILE"
    fi

    echo "mysqli.default_socket = $SockPath"
    echo "pdo_mysql.default_socket = $SockPath"

else

    echo "WARNING: MySQL socket unavailable."
    echo "Skipping MySQL socket configuration."

fi

    fi


    # ------------------------------------------------
    # Test PHP-FPM configuration
    # ------------------------------------------------

    echo "Testing PHP-FPM configuration..."

    if "$PHP_FPM" \
        -t \
        -y "$PHP_FPM_CONF"; then

        echo "PHP-FPM configuration OK."

    else

        echo "WARNING: PHP ${PHP_DOT_VERSION} configuration test FAILED."
        echo "Skipping service restart."
        continue

    fi


    # ------------------------------------------------
    # Restart + enable service
    # ------------------------------------------------

    if systemctl enable --now "$SERVICE"; then
        echo "PHP ${PHP_DOT_VERSION} FPM started successfully."
        echo "Enabled automatically after reboot."
    else
        echo "WARNING: Failed to start/enable $SERVICE"
    fi

done


# --------------------------------------------------
# Final status
# --------------------------------------------------

echo
echo "[4/4] Final PHP-FPM status"
echo "=================================================="

for VERSION in "${PHP_VERSIONS[@]}"; do

    PHP_DOT_VERSION="${VERSION:0:1}.${VERSION:1}"
    SERVICE="ol-php${VERSION}-fpm"

    if systemctl is-active --quiet "$SERVICE" 2>/dev/null; then

        echo "PHP ${PHP_DOT_VERSION}: RUNNING"

    elif systemctl list-unit-files "$SERVICE.service" \
        --no-legend 2>/dev/null | grep -q "$SERVICE"; then

        echo "PHP ${PHP_DOT_VERSION}: INSTALLED but NOT RUNNING"

    else

        echo "PHP ${PHP_DOT_VERSION}: NOT INSTALLED"

    fi

done

echo
echo "=================================================="
echo " UberPanel PHP installation completed"
echo "=================================================="
