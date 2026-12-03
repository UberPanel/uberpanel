#!/usr/bin/env bash
# Deliver mail through Dovecot LMTP instead of the deliver pipe (required for Dovecot 2.4 / Debian 13).
set -euo pipefail
command -v postconf >/dev/null && [[ -f /etc/dovecot/dovecot.conf ]] || exit 0
apt-get install -y -q dovecot-lmtpd >/dev/null 2>&1 || true
C=/etc/dovecot/dovecot.conf
if ! grep -q 'dovecot-lmtp' "$C"; then
  cp -a "$C" "$C.pre-lmtp"
  sed -i -E 's/^protocols = (.*)$/protocols = \1 lmtp/; s/ lmtp lmtp/ lmtp/' "$C"
  pm="postmaster@$(hostname -f 2>/dev/null || hostname)"
  cat >> "$C" <<CONF

service lmtp {
  unix_listener /var/spool/postfix/private/dovecot-lmtp {
    mode = 0600
    user = postfix
    group = postfix
  }
}

protocol lmtp {
  postmaster_address = $pm
}
CONF
  if ! doveconf -n >/dev/null 2>&1; then cp -a "$C.pre-lmtp" "$C"; echo "dovecot config check failed, kept old config" >&2; exit 0; fi
  systemctl restart dovecot
fi
postconf -e 'virtual_transport = lmtp:unix:private/dovecot-lmtp'
systemctl reload postfix || true
