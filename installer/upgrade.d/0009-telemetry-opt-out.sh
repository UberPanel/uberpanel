#!/usr/bin/env bash
set -euo pipefail
: "${RELEASE_ROOT:?}"
stage="$(mktemp /usr/local/sbin/.uberpanel-telemetry.XXXXXX)"
trap 'rm -f "$stage"' EXIT
install -m 0755 "$RELEASE_ROOT/installer/bin/uberpanel-telemetry" "$stage"
python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$stage"
mv -f "$stage" /usr/local/sbin/uberpanel-telemetry
