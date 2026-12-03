#!/usr/bin/env bash
# Post-install smoke test. Run as root ON a freshly installed test server (never production:
# it creates a test account, a site, a database and a mailbox).
#   bash scripts/smoke-test.sh
set -uo pipefail
PORT="$(cat /etc/olspanel/port)"; B="https://127.0.0.1:$PORT"
ADMIN_PW="$(sed -n 's/^Panel password: *//p' /root/uberpanel-credentials.txt)"
J="$(mktemp)"; T="$(mktemp -d)"; trap 'rm -rf "$J" "$T"' EXIT
pass=0; failn=0
ok()  { echo "PASS  $1"; pass=$((pass+1)); }
bad() { echo "FAIL  $1"; failn=$((failn+1)); }
chk() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
csrf() { grep -o 'csrfmiddlewaretoken" value="[^"]*' "$1" | head -1 | cut -d'"' -f3; }

for s in mariadb lsws cp postfix dovecot pdns pure-ftpd-mysql opendkim uberpanel-update.timer; do
  chk "service $s active" "systemctl is-active --quiet $s"
done
chk "MariaDB not listening publicly" "! ss -Hltn | grep -E ':3306 ' | grep -vqE '127.0.0.1|\[::1\]'"
chk "OLS WebAdmin 7080 not reachable from firewall" "! ufw status | grep -q 7080"
chk "panel login page 200" "[[ \$(curl -sk -o /dev/null -w %{http_code} $B/login/) == 200 ]]"

curl -sk -c "$J" -b "$J" "$B/login/" -o "$T/l"
code=$(curl -sk -c "$J" -b "$J" -e "$B/login/" -o /dev/null -w '%{redirect_url}' \
  --data-urlencode "csrfmiddlewaretoken=$(csrf "$T/l")" -d username=admin --data-urlencode "password=$ADMIN_PW" "$B/login/")
[[ "$code" == *"/whm/"* ]] && ok "admin login" || bad "admin login ($code)"

PHPV="$(ls -d /usr/local/lsws/lsphp8* | sed -E 's|.*lsphp8([0-9])$|8.\1|' | sort -V | tail -1)"
uberpanel adduser --first_name Smoke --last_name Test --email smoke@example.test --username smoketest \
  --password Smoke-Pass-2026x --domain smoke.test --pkg_id 1 --php_version "$PHPV" >/dev/null 2>&1
chk "account + site created" "mysql -N panel -e 'select 1 from domain where domain=\"smoke.test\"' | grep -q 1"
DOCROOT="$(getent passwd smoketest | cut -d: -f6)/public_html"
echo '<?php echo "php ".PHP_VERSION;' > "$DOCROOT/v.php" && chown smoketest: "$DOCROOT/v.php"
sleep 3
chk "site serves PHP over http" "curl -s -H 'Host: smoke.test' http://127.0.0.1/v.php | grep -q '^php 8'"
chk "site serves over https" "curl -sk --resolve smoke.test:443:127.0.0.1 https://smoke.test/v.php | grep -q '^php 8'"
chk "DNS zone answers" "dig +short @127.0.0.1 smoke.test A | grep -q ."

DID=$(mysql -N panel -e 'select id from domain where domain="smoke.test"')
rm -f "$J"; curl -sk -c "$J" -b "$J" "$B/login/" -o "$T/l"
curl -sk -c "$J" -b "$J" -e "$B/login/" -o /dev/null --data-urlencode "csrfmiddlewaretoken=$(csrf "$T/l")" \
  -d username=smoketest -d password=Smoke-Pass-2026x "$B/login/"
curl -sk -c "$J" -b "$J" "$B/email_accounts_create/" -o "$T/e"
curl -sk -c "$J" -b "$J" -e "$B/email_accounts_create/" -o /dev/null --data-urlencode "csrfmiddlewaretoken=$(csrf "$T/e")" \
  -d "username=info&domain=$DID" -d password=Mail-Pass-2026x -d passwordc=Mail-Pass-2026x "$B/email_accounts_create/"
chk "mailbox created" "mysql -N panel -e 'select 1 from email_users where email=\"info@smoke.test\"' | grep -q 1"
printf 'Subject: smoke\nTo: info@smoke.test\n\nsmoke-body-42\n' | /usr/sbin/sendmail info@smoke.test; sleep 5
chk "mail delivered and readable over IMAP" "python3 - <<'PY'
import imaplib,ssl
m=imaplib.IMAP4('127.0.0.1',143); m.starttls(ssl_context=ssl._create_unverified_context())
m.login('info@smoke.test','Mail-Pass-2026x'); n=m.select('INBOX')[1][0]
assert b'smoke-body-42' in m.fetch(n,'(BODY[TEXT])')[1][0][1]
PY"
curl -sk -c "$J" -b "$J" "$B/webmail_service/info@smoke.test/" -o "$T/w"
curl -sk -c "$J" -b "$J" -L -e "$B/webmail_service/info@smoke.test/" -o "$T/r" \
  --data-urlencode "csrfmiddlewaretoken=$(csrf "$T/w")" -d plugin_name=roundcube "$B/webmail_service/info@smoke.test/"
chk "Roundcube single sign-on opens inbox" "grep -q 'Roundcube Webmail :: Inbox' $T/r"
curl -sk -c "$J" -b "$J" -L "$B/phpmyadmin_view/" -o "$T/p"
chk "phpMyAdmin single sign-on" "grep -q 'phpMyAdmin 5' $T/p"
chk "self-updater runs" "uberpanel-update version"
chk "telemetry dry run" "uberpanel-telemetry heartbeat --dry-run"

echo "---- $pass passed, $failn failed"
[[ $failn -eq 0 ]]
