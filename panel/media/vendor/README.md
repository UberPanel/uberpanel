# Bundled frontend assets

These files are served locally. No CDN, font service, or runtime download is needed.
`SOURCES.json` records official source archive URLs, pinned tags/commits and the
SHA256 of each downloaded archive. Each bundle retains its upstream license.
`SHA256SUMS` records shipped file hashes and is verified by `scripts/check.sh`.

Font Awesome 6 includes its version 4 compatibility aliases. Tabler only needs
three icons; their original SVGs are rendered with the local `icons.css` mask
rules. Material menu/arrow icons use the panel's existing Material Design Icons.

When updating, download the official source archive, verify its provenance,
record its checksum and revision, retain the license, then regenerate this
folder's SHA256SUMS (excluding SHA256SUMS itself). Do not add a runtime fetch.
