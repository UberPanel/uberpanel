#!/usr/bin/env bash
# Uberpanel installer bootstrap — Debian 12 (bookworm) and Debian 13 (trixie).
#
#   curl -fsSL https://raw.githubusercontent.com/UberPanel/uberpanel/main/install.sh | sudo bash
#
# Options (append after `bash -s --` when piping):
#   --version X.Y.Z     install a specific release instead of the latest
#   --prerelease        allow pre-releases when picking the latest version
#   --local DIR         install from a local checkout (development/testing)
#   --no-telemetry      do not send the anonymous install/heartbeat ping
#   --php "82 83 84"    LiteSpeed PHP versions to install (default: 81 82 83 84 85)
#   --port N            panel port (default: random 2000-9999)
#   --yes               do not ask for confirmation
#
# The release tarball is verified against SHA256SUMS, and SHA256SUMS is
# verified with the release signing key embedded below before anything runs.
set -Eeuo pipefail

REPO="UberPanel/uberpanel"
SIG_NAMESPACE="uberpanel-release"
SIG_IDENTITY="release@uberpanel"
# Keep in sync with installer/keys/allowed_signers (scripts/check.sh enforces it).
ALLOWED_SIGNERS='release@uberpanel namespaces="uberpanel-release" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAEl66d5/1DXaL+PO1IKCmbgDnRDUvnv3hzde7JyuOy3'

RELEASE_VERSION="" PRERELEASE=0 LOCAL="" PASS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) RELEASE_VERSION="${2#v}"; shift 2 ;;
    --prerelease) PRERELEASE=1; shift ;;
    --local) LOCAL="$2"; shift 2 ;;
    --php|--port) PASS+=("$1" "$2"); shift 2 ;;
    --no-telemetry|--yes) PASS+=("$1"); shift ;;
    -h|--help) sed -n '2,16p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

die() { echo "error: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root (sudo bash install.sh)"
. /etc/os-release
[[ "${ID:-}" == "debian" && "${VERSION_ID:-}" =~ ^(12|13)$ ]] \
  || die "Uberpanel supports Debian 12 and Debian 13 only (found ${PRETTY_NAME:-unknown})"
case "$(uname -m)" in x86_64|aarch64) ;; *) die "unsupported architecture $(uname -m)" ;; esac

export DEBIAN_FRONTEND=noninteractive
need=()
for b in curl tar ssh-keygen sha256sum python3; do command -v "$b" >/dev/null || need+=("$b"); done
if [[ ${#need[@]} -gt 0 ]]; then
  apt-get update -qq
  apt-get install -y -qq ca-certificates curl tar openssh-client coreutils python3 >/dev/null
fi

if [[ -n "$LOCAL" ]]; then
  SRC="$(cd "$LOCAL" && pwd)"
  [[ -f "$SRC/installer/setup.sh" ]] || die "$SRC is not an uberpanel checkout"
  exec bash "$SRC/installer/setup.sh" --source "$SRC" "${PASS[@]}"
fi

WORK="$(mktemp -d /tmp/uberpanel-install.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if [[ -z "$RELEASE_VERSION" ]]; then
  RELEASE_VERSION="$(curl -fsSL -H 'Accept: application/vnd.github+json' \
      "https://api.github.com/repos/$REPO/releases?per_page=30" | PRE="$PRERELEASE" python3 -c '
import json, os, sys
pre = os.environ["PRE"] == "1"
for r in json.load(sys.stdin):
    if r.get("draft") or (r.get("prerelease") and not pre):
        continue
    print(r["tag_name"].lstrip("v")); break
')"
  [[ -n "$RELEASE_VERSION" ]] || die "no published release found (try --prerelease)"
fi

echo "==> Uberpanel $RELEASE_VERSION"
base="https://github.com/$REPO/releases/download/v$RELEASE_VERSION"
tarball="uberpanel-$RELEASE_VERSION.tar.gz"
for f in "$tarball" SHA256SUMS SHA256SUMS.sig; do
  curl -fsSL --retry 3 -o "$WORK/$f" "$base/$f" || die "download failed: $base/$f"
done

printf '%s\n' "$ALLOWED_SIGNERS" > "$WORK/allowed_signers"
ssh-keygen -Y verify -f "$WORK/allowed_signers" -I "$SIG_IDENTITY" -n "$SIG_NAMESPACE" \
  -s "$WORK/SHA256SUMS.sig" < "$WORK/SHA256SUMS" >/dev/null 2>&1 \
  || die "release signature verification FAILED — refusing to install"
(cd "$WORK" && grep -E "  $tarball\$" SHA256SUMS | sha256sum -c --quiet -) \
  || die "checksum mismatch for $tarball"
echo "==> signature and checksum OK"

mkdir -p "$WORK/src"
tar -xzf "$WORK/$tarball" -C "$WORK/src" --no-same-owner
SRC="$WORK/src/uberpanel-$RELEASE_VERSION"
[[ -f "$SRC/installer/setup.sh" ]] || die "release archive is missing installer/setup.sh"
bash "$SRC/installer/setup.sh" --source "$SRC" "${PASS[@]}"
