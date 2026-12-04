#!/usr/bin/env bash
# Static checks run by CI and by scripts/release.sh. Exits non-zero on failure.
set -euo pipefail
cd "$(dirname "$0")/.."
fail=0

echo "== VERSION"
grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' VERSION || { echo "VERSION is not semver"; fail=1; }

echo "== shell syntax"
while IFS= read -r -d '' f; do
  bash -n "$f" || { echo "syntax error: $f"; fail=1; }
  if grep -q $'\r' "$f"; then echo "CRLF line endings: $f"; fail=1; fi
done < <(find install.sh installer scripts panel/scripts -path installer/3rdparty -prune -o -type f \( -name '*.sh' -o -path '*/upgrade.d/*' ! -name '*.md' -o -path 'installer/bin/*' ! -name 'uberpanel-update' ! -name 'uberpanel-telemetry' \) -print0)

if command -v shellcheck >/dev/null; then
  echo "== shellcheck (errors only)"
  find install.sh installer scripts panel/scripts -path installer/3rdparty -prune -o -type f -name '*.sh' -print0 | xargs -0 -r shellcheck -S error || fail=1
fi

echo "== local frontend assets"
python3 scripts/check-frontend.py || fail=1

echo "== executable bits"
for f in install.sh installer/setup.sh installer/sql/database_update.sh installer/bin/*; do
  [[ "$(git ls-files -s "$f" | cut -c1-6)" == "100755" ]] || { echo "not executable in git: $f"; fail=1; }
done

echo "== python syntax"
python3 -m compileall -q panel >/dev/null || fail=1
for f in installer/bin/uberpanel-update installer/bin/uberpanel-telemetry; do
  python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$f" || { echo "syntax error: $f"; fail=1; }
done

echo "== release signer embedded in install.sh matches installer/keys/allowed_signers"
embedded="$(sed -n "s/^ALLOWED_SIGNERS='\(.*\)'$/\1/p" install.sh)"
grep -qxF -- "$embedded" installer/keys/allowed_signers || { echo "install.sh ALLOWED_SIGNERS is out of sync"; fail=1; }

echo "== no secrets / private keys committed"
if git grep -nIE -- '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----' -- . ':!scripts/check.sh'; then
  echo "private key material found"; fail=1
fi
for f in panel/etc/mysqlPassword panel/db.sqlite3 panel/key.pem panel/cert.pem; do
  git ls-files --error-unmatch "$f" >/dev/null 2>&1 && { echo "must not be committed: $f"; fail=1; }
done

echo "== no upstream fetches"
if git grep -nE 'https?://([a-z0-9-]+\.)*olspanel(cp)?\.com|https?://github\.com/osmanfc/olsapp' -- panel installer ':!*.md' >/dev/null; then
  echo "olspanel.com URLs are not allowed (nothing may be fetched from upstream):"
  git grep -nE 'https?://([a-z0-9-]+\.)*olspanel(cp)?\.com|https?://github\.com/osmanfc/olsapp' -- panel installer ':!*.md' || true
  fail=1
fi

exit $fail
