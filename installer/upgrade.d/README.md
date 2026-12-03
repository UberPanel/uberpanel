One-shot system migrations run by `uberpanel-update` after the code is updated.
Name them `NNNN-short-name.sh` (4 digits, run in order). Each runs once per server as root,
non-interactive, with `PANEL_DIR` and `RELEASE_ROOT` set. Must be idempotent. See AGENTS.md.
