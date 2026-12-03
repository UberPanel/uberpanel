#!/usr/bin/env bash
# Cut a signed Uberpanel release.  Usage: scripts/release.sh X.Y.Z[-pre] [--dry-run]
#
# Requires: clean main in sync with origin, a "## [X.Y.Z]" section in
# CHANGELOG.md, gh CLI logged in, and the signing key at
# $UBERPANEL_SIGNING_KEY (default ~/.config/uberpanel/release-signing-key)
# whose public half is in installer/keys/allowed_signers.
set -euo pipefail
cd "$(dirname "$0")/.."

VER="${1:-}"; DRY="${2:-}"
KEY="${UBERPANEL_SIGNING_KEY:-$HOME/.config/uberpanel/release-signing-key}"
NS="uberpanel-release"; ID="release@uberpanel"
die() { echo "release: $*" >&2; exit 1; }

[[ "$VER" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)(-[0-9A-Za-z.-]+)?$ ]] || die "usage: $0 X.Y.Z[-pre] [--dry-run]"
PRE=""; [[ -n "${BASH_REMATCH[4]}" ]] && PRE="--prerelease"
TAG="v$VER"
CUR="$(cat VERSION)"

newer() { python3 - "$1" "$2" <<'PY'
import re,sys
def k(v):
    m=re.match(r"^(\d+)\.(\d+)\.(\d+)(?:-(.+))?$",v); a=tuple(map(int,m.groups()[:3])); p=m.group(4)
    return a+(((1,),) if p is None else ((0,)+tuple((0,int(x),"") if x.isdigit() else (1,0,x) for x in p.split(".")),))
sys.exit(0 if k(sys.argv[1])>k(sys.argv[2]) else 1)
PY
}
newer "$VER" "$CUR" || die "$VER is not newer than current VERSION $CUR"

[[ "$(git rev-parse --abbrev-ref HEAD)" == main ]] || die "not on main"
[[ -z "$(git status --porcelain)" ]] || die "working tree not clean"
if [[ "$DRY" != "--dry-run" ]]; then
  git fetch -q origin main
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "main is not in sync with origin/main"
fi
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
grep -q "^## \[$VER\]" CHANGELOG.md || die "CHANGELOG.md has no '## [$VER]' section"
[[ -f "$KEY" ]] || die "signing key not found: $KEY"
grep -qF "$(cut -d' ' -f2 "$KEY.pub")" installer/keys/allowed_signers || die "signing key is not in installer/keys/allowed_signers"

scripts/check.sh

NOTES="$(awk -v v="$VER" '$0 ~ "^## \\[" v "\\]" {f=1; next} /^## \[/ {f=0} f' CHANGELOG.md)"
[[ -n "${NOTES//[[:space:]]/}" ]] || die "CHANGELOG section for $VER is empty"

echo "$VER" > VERSION
git add VERSION
git commit -q -m "Release $TAG"
git tag -a "$TAG" -m "Uberpanel $TAG"

DIST="dist/$TAG"; rm -rf "$DIST"; mkdir -p "$DIST"
TARBALL="uberpanel-$VER.tar.gz"
git archive --format=tar --prefix="uberpanel-$VER/" "$TAG" | gzip -n -9 > "$DIST/$TARBALL"
( cd "$DIST" && sha256sum "$TARBALL" > SHA256SUMS )
ssh-keygen -q -Y sign -f "$KEY" -n "$NS" "$DIST/SHA256SUMS"
ssh-keygen -Y verify -f installer/keys/allowed_signers -I "$ID" -n "$NS" \
  -s "$DIST/SHA256SUMS.sig" < "$DIST/SHA256SUMS" >/dev/null || die "signature self-check failed"
( cd "$DIST" && sha256sum -c --quiet SHA256SUMS ) || die "checksum self-check failed"
echo "built and signed $DIST:"; ls -l "$DIST"

if [[ "$DRY" == "--dry-run" ]]; then
  git tag -d "$TAG" >/dev/null; git reset -q --hard HEAD~1
  echo "dry run: release commit and tag removed, artifacts kept in $DIST"
  exit 0
fi

git push -q origin main "$TAG"
# Name the repo explicitly: with several remotes gh can't pick one on its own.
GH_REPO="$(git remote get-url origin | sed -E 's#^(https://github.com/|git@github.com:)##; s#\.git$##')"
gh release create "$TAG" -R "$GH_REPO" "$DIST/$TARBALL" "$DIST/SHA256SUMS" "$DIST/SHA256SUMS.sig" \
  --title "Uberpanel $TAG" --notes "$NOTES" --verify-tag $PRE
echo "released $TAG"
