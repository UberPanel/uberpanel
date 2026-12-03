#!/usr/bin/env bash
# Adds the official LiteSpeed apt repository (Debian 12/13) with pinned signing keys.
# Replaces upstream OLSPanel's repo.sh, which swapped in olspanel.com's own apt repository.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. /etc/os-release
case "$VERSION_CODENAME" in bookworm|trixie) ;; *) echo "unsupported Debian release: $VERSION_CODENAME" >&2; exit 1;; esac
install -m 0644 "$HERE/keys/lst_repo.gpg" /usr/share/keyrings/uberpanel-litespeed.gpg
install -m 0644 "$HERE/keys/lst_debian_repo.gpg" /usr/share/keyrings/uberpanel-litespeed-legacy.gpg
rm -f /etc/apt/sources.list.d/lst_debian_repo.list /etc/apt/trusted.gpg.d/lst_debian_repo.gpg
cat > /etc/apt/sources.list.d/litespeed.list <<LIST
deb [signed-by=/usr/share/keyrings/uberpanel-litespeed.gpg,/usr/share/keyrings/uberpanel-litespeed-legacy.gpg] http://rpms.litespeedtech.com/debian/ $VERSION_CODENAME main
LIST
apt-get update -q
