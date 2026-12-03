# Changelog

All notable changes to Uberpanel. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versioning: [SemVer](https://semver.org/). Upstream OLSPanel history is in git before commit `bb83ffe`.

## [Unreleased]

## [0.1.0-alpha.1] - 2026-12-03
First pre-release of the fork. Not for production.

### Added
- `uberpanel-update`: signed self-updates from GitHub Releases (ed25519 SSH signature
  over `SHA256SUMS`), automatic backup and rollback if the panel fails its health check,
  daily `uberpanel-update.timer` (auto-installs same-major releases when enabled).
- `scripts/release.sh` and `scripts/check.sh` release tooling; CI workflow.
- Per-install Django `SECRET_KEY` (`/etc/olspanel/secret_key`).

### Changed
- Panel served by gunicorn over TLS instead of the closed `olspanelcp` launcher.
- Django 4.1 → 5.2 LTS; dependencies pinned in `panel/requirements.txt`.
- Database schema update script is shipped in the repo instead of downloaded.
- Version is read from `VERSION`; update checks query GitHub instead of olspanel.com
  and no longer send OS/version details.

### Removed
- License middleware, license page/activation, cp.olspanel.com notices and plugin marketplace.
- Ubuntu and CentOS support (Debian 12/13 only).

### Security
- Shared SSL private key and pre-filled `db.sqlite3`/`key.pem` from upstream are no longer shipped.
