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
done < <(find installer scripts -type f \( -name '*.sh' -o -path '*/upgrade.d/*' ! -name '*.md' \) -print0)

if command -v shellcheck >/dev/null; then
  echo "== shellcheck (errors only)"
  find installer scripts -type f -name '*.sh' -print0 | xargs -0 -r shellcheck -S error || fail=1
fi

echo "== python syntax"
python3 -m compileall -q panel >/dev/null || fail=1
python3 -m py_compile installer/bin/uberpanel-update || fail=1

echo "== no secrets / private keys committed"
if git grep -nIE -- '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----' -- . ':!scripts/check.sh'; then
  echo "private key material found"; fail=1
fi
for f in panel/etc/mysqlPassword panel/db.sqlite3 panel/key.pem panel/cert.pem; do
  git ls-files --error-unmatch "$f" >/dev/null 2>&1 && { echo "must not be committed: $f"; fail=1; }
done

echo "== no upstream fetches"
if git grep -nE 'https?://([a-z0-9-]+\.)*olspanel(cp)?\.com' -- panel installer ':!*.md' >/dev/null; then
  echo "WARN: olspanel.com URLs still present (tracked in AGENTS.md backlog):"
  git grep -cE 'https?://([a-z0-9-]+\.)*olspanel(cp)?\.com' -- panel installer ':!*.md' || true
fi

exit $fail
