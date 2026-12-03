#!/usr/bin/env bash
set -euo pipefail
: "${PANEL_DIR:?}" "${RELEASE_ROOT:?}"
install -m 0644 "$RELEASE_ROOT/installer/bin/motd.sh" /etc/profile.d/uberpanel.sh
# Remove only the original artwork, preserving any administrator replacements.
if [[ -f "$PANEL_DIR/media/logo.png" ]]; then
    actual="$(sha256sum "$PANEL_DIR/media/logo.png")"
    [[ "${actual%% *}" != a53ed6e0ee680b0d861c4573d489e6ab7fe1600c2e92b25dd1cdd0bab342451b ]] || rm -- "$PANEL_DIR/media/logo.png"
fi
if [[ -f "$PANEL_DIR/media/ow.png" ]]; then
    actual="$(sha256sum "$PANEL_DIR/media/ow.png")"
    [[ "${actual%% *}" != e7c281d67e489d16532c18a1b586c0ae6d0c15b82324a8ee16426c300decdde2 ]] || rm -- "$PANEL_DIR/media/ow.png"
fi
if [[ -f "$PANEL_DIR/media/logoo.png" ]]; then
    actual="$(sha256sum "$PANEL_DIR/media/logoo.png")"
    [[ "${actual%% *}" != a4afcdbab5e6e5a021a817bb42a9347db963cbebbc2839b35d70696d244ff64f ]] || rm -- "$PANEL_DIR/media/logoo.png"
fi
