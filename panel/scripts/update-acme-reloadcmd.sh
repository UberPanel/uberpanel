#!/usr/bin/env bash
#
# Update acme.sh Le_ReloadCmd for every domain configuration.
#
# OpenLiteSpeed: /usr/local/lsws/bin/lswsctrl restart
# Apache Debian: systemctl restart apache2
# Apache RHEL:   systemctl restart httpd
#

set -Eeuo pipefail

ACME_HOME="/root/.acme.sh"
SERVER_TYPE="${1:-}"

if [[ -z "$SERVER_TYPE" ]]; then
    echo "Usage: $0 <openlitespeed|apache>"
    exit 1
fi

SERVER_TYPE="$(printf '%s' "$SERVER_TYPE" | tr '[:upper:]' '[:lower:]')"

case "$SERVER_TYPE" in
    openlitespeed|ols)
        RELOAD_CMD="/usr/local/lsws/bin/lswsctrl restart"
        ;;
    apache|apache_openlitespeed|apache_nginx)
        # Detect OS family
        if [[ ! -r /etc/os-release ]]; then
            echo "[ERROR] Cannot detect OS: /etc/os-release is missing."
            exit 1
        fi

        . /etc/os-release

        OS_ID="${ID,,}"
        OS_LIKE="${ID_LIKE:-}"

        if [[ "$OS_ID" == "ubuntu" ||
              "$OS_ID" == "debian" ||
              "$OS_ID" == "linuxmint" ||
              " $OS_LIKE " == *" debian "* ]]; then
            RELOAD_CMD="systemctl restart apache2"
        elif [[ "$OS_ID" == "centos" ||
                "$OS_ID" == "rhel" ||
                "$OS_ID" == "rocky" ||
                "$OS_ID" == "almalinux" ||
                "$OS_ID" == "ol" ||
                " $OS_LIKE " == *" rhel "* ||
                " $OS_LIKE " == *" fedora "* ]]; then
            RELOAD_CMD="systemctl restart httpd"
        else
            echo "[ERROR] Unsupported OS: $OS_ID ($OS_LIKE)"
            exit 1
        fi
        ;;
    *)
        echo "[ERROR] Unknown server type: '$SERVER_TYPE'"
        exit 1
        ;;
esac

# ------------------------------------------------------------
# Encode command in acme.sh configuration format
# ------------------------------------------------------------

ENCODED_CMD="$(printf '%s' "$RELOAD_CMD" | base64 -w 0)"
NEW_VALUE="Le_ReloadCmd='__ACME_BASE64__START_${ENCODED_CMD}__ACME_BASE64__END_'"

echo "[INFO] Server type : $SERVER_TYPE"
echo "[INFO] Reload cmd  : $RELOAD_CMD"
echo "[INFO] Searching   : $ACME_HOME"

if [[ ! -d "$ACME_HOME" ]]; then
    echo "[ERROR] acme.sh directory not found: $ACME_HOME"
    exit 1
fi

UPDATED=0
UNCHANGED=0
SKIPPED=0

# ------------------------------------------------------------
# Update all domain .conf files, including ECC configurations
# ------------------------------------------------------------

while IFS= read -r -d '' CONF_FILE; do
    if ! grep -qE '^[[:space:]]*Le_ReloadCmd=' "$CONF_FILE"; then
        echo "[SKIP] No Le_ReloadCmd: $CONF_FILE"
        ((SKIPPED+=1))
        continue
    fi

    if grep -Fxq "$NEW_VALUE" "$CONF_FILE"; then
        echo "[OK] Already correct: $CONF_FILE"
        ((UNCHANGED+=1))
        continue
    fi

    # Create a timestamped backup before modifying
    BACKUP="${CONF_FILE}.bak.$(date +%Y%m%d%H%M%S)"
    cp -p -- "$CONF_FILE" "$BACKUP"

    # Replace the complete Le_ReloadCmd assignment
    TEMP_FILE="$(mktemp)"
    if ! awk -v replacement="$NEW_VALUE" '
        /^[[:space:]]*Le_ReloadCmd=/ {
            print replacement
            found = 1
            next
        }
        { print }
        END {
            if (!found) exit 1
        }
    ' "$CONF_FILE" > "$TEMP_FILE"; then
        rm -f -- "$TEMP_FILE"
        echo "[ERROR] Failed to update: $CONF_FILE"
        continue
    fi

    # Preserve original ownership and permissions
    chown --reference="$CONF_FILE" "$TEMP_FILE"
    chmod --reference="$CONF_FILE" "$TEMP_FILE"

    if cat "$TEMP_FILE" > "$CONF_FILE"; then
        echo "[UPDATED] $CONF_FILE"
        ((UPDATED+=1))
    else
        cp -p -- "$BACKUP" "$CONF_FILE"
        echo "[ERROR] Update failed; restored backup: $CONF_FILE"
    fi

    rm -f -- "$TEMP_FILE"

done < <(find "$ACME_HOME" -type f -name '*.conf' -print0)

echo
echo "========== SUMMARY =========="
echo "Updated  : $UPDATED"
echo "Unchanged: $UNCHANGED"
echo "Skipped  : $SKIPPED"
echo "Command  : $RELOAD_CMD"
