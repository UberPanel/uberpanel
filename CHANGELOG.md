# Changelog

All notable changes to Uberpanel. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versioning: [SemVer](https://semver.org/). Upstream OLSPanel history is in git before commit `6eff9d5`.

## [Unreleased]

### Added
- Add an explicit root-only MongoDB 8.0 to 9.0 standalone upgrade command for
  Debian 12, with cold backups, saved packages/checksums and authenticated data
  verification. Retain FCV 8.0; refuse unsupported Debian 13 source upgrades.

### Security
- Normalize bundled-application paths before selecting CGI privileges; prevent
  encoded/dot-path olsapp aliases from bypassing account isolation and private-file
  restrictions. Reject filesystem aliases and repeatedly encoded paths.
- Replace olsapp's browser API credentials with a session-bound, single-use handoff;
  execute PHP as the hosting account against immutable root-owned installer code.
- Authorize only scoped loopback installer API operations with request-lifetime
  capabilities; validate database identifiers without enabling the public API.
- Protect olsapp actions with CSRF tokens, isolate PHP sessions, restrict direct access
  to installer internals, and repair world-readable saved application credentials.

- Prevent account CGI from inheriting root-service environment secrets; verify the
  real CGI UID and environment with a runtime canary. Keep CGI errors in private
  panel logs rather than a predictable /tmp file or browser responses.

### Fixed
- Replace the remaining eight toast bounce transitions with stationary 150ms fades;
  use finite 1ms reduced-motion transitions to preserve animation completion callbacks
  and keep the compatibility loading indicator steady when reduced motion is requested.
- Improve muted and status-text contrast, editor/file-manager controls and progress
  labels; use consistent system typography and readable sidebar/viewer labels.
- Give sidebar branding breathing room and retain visible keyboard focus.
- Initialize phpBB using its official CLI instead of stale SQL, verify its installed
  version before success, and handle upstream download failures without a PHP fatal.
- Build Silverstripe with LiteSpeed PHP 8.3 and a dependency lock resolved on PHP 8.3;
  reject incompatible website PHP versions before database creation.

## [0.1.0-alpha.2] - 2026-12-04

### Added
- New Debian 12/13 installer (`install.sh` bootstrap + `installer/setup.sh`): verifies the
  signed release, uses only official sources (Debian, LiteSpeed repo with pinned keys,
  PyPI, phpMyAdmin/Roundcube/acme.sh by pinned sha256). Generates unique DB, admin,
  WebAdmin, TLS, phpMyAdmin and Roundcube secrets per install; credentials go to
  `/root/uberpanel-credentials.txt`.
- `uberpanel` CLI (`olspanel` kept as an alias), anonymous opt-out install telemetry
  (`uberpanel-telemetry`, disable with `--no-telemetry` or `/etc/uberpanel/telemetry.conf`).
- Dovecot 2.4 config for Debian 13.
- olsapp, phpMyAdmin and Roundcube glue vendored in `installer/3rdparty/`.

### Changed
- Document signed-release installation, requirements, service ports, telemetry opt-out,
  disposable VM smoke/security/application tests and the remaining security backlog.
- Replace upstream UI branding with UberPanel, original SVG artwork, and a local About page retaining GPL/upstream attribution. Preserve custom branding, compatibility paths and CLI alias; refresh the login MOTD on upgrades.

- Serve pinned frontend libraries, fonts and icons locally with their licenses and
  checksum manifests; reject remote template/CSS asset loads in static checks.
- Add a same-origin Content Security Policy. Legacy inline scripts/styles and local
  data images remain supported; external resource origins are blocked.
- Public IP lookup uses the installer-detected address, then the project's own endpoint
  instead of ifconfig.me.
- Mail configs use the server's own hostname (upstream shipped the author's hostname).

### Fixed
- Restore the upgrade-hook ledger on rollback so later upgrades reapply required system/application migrations, including backups made by older updaters.
- Preserve installed PHP applications and plugin configurations during signed updates; recover them from the pre-update backup when upgrading with an older updater.
- Preserve the requested release version when loading Debian OS metadata in the signed installer bootstrap.
- Support Debian 13 using MongoDB's newly available official signed 9.0 repository;
  retain MongoDB 8.0 on Debian 12 and refuse implicit release-series changes.
- Protect stored add-on credentials with mode 600 and remove phpMyMongo's unused
  Rainloop installer command and bundled query logs.

- Disable ImunifyAV's dedicated apt repositories as well as its background units;
  remove recognized obsolete app assets on upgrade and check bundled app HTML/PHP
  and JavaScript asset markup for remote loads.
- Honor UBERPANEL_NO_TELEMETRY=1 during installation and direct telemetry commands;
  persist installer opt-out and refresh the installed helper with hook 0009.
- Remove mysql.W003 for external SSO tokens: index a unique SHA256 digest instead
  of VARCHAR(500), preserve long existing tokens, and keep old-code writes usable
  after rollback. Migration 0006 adopts the SQL-managed table safely and is resumable.
- Replace olsapp's Laravel, Silverstripe, phpBB and WordPress mirror/latest archives
  with pinned official sources and SHA256 verification. Bundle Composer locks and
  run dependency installation as the hosting account. Missing recipes fail locally;
  remove the upstream version callback and refresh installed olsapp with hook 0008.
- MongoDB add-on uses MongoDB's official signed-by repositories (8.0 on Debian 12,
  9.0 on Debian 13), refuses unsupported systems before modifying the system, and
  provisions credentials without JavaScript interpolation or password logging.
  Authentication is enabled before the localhost-only server starts.
- PostgreSQL add-on honors the requested admin role, rejects missing passwords,
  provisions with quoted SQL, preserves local peer access for maintenance, and
  restricts TCP listeners to localhost. The panel stores its password with mode 600.
- Restore phpPgAdmin password-form login; upgrade hook 0004 repairs installed copies.

- No code path downloads from olspanel.com any more (`scripts/check.sh` now fails on it).
  PostgreSQL/MongoDB add-ons use Debian's php-pgsql/php-mongodb and shipped module zips;
  admin menu links point to UberPanel.
- Removed: Softaculous (proprietary) and CSF (discontinued upstream; UFW is used).

- Open-source `userlimit` (systemd slice CPUQuota/MemoryMax) and `node-launcher`
  (one hardened systemd unit per Node.js app, running as the site user) replace
  upstream's closed binaries; upgrade hook 0003 swaps them in on existing servers.
- LiteSpeed repo, PHP, Apache, port and acme helper scripts are shipped in
  `panel/scripts/` instead of being downloaded from olspanel.com.

- Mail delivery on Debian 13 (Dovecot 2.4): Postfix now delivers through Dovecot LMTP
  instead of the `deliver` pipe, which could not read the TLS key as `vmail`.
- DNS on Debian 13 (PowerDNS 4.9): add the `domains.options`/`catalog` columns.
- phpMyAdmin opened from a user account before its first database is created: the login is
  now created on demand (upstream sent an error message as the password).
- Servers upgraded from OLSPanel move to LMTP delivery (`upgrade.d/0002`).

### Removed
- Remove unused olsapp vendor demo HTML and obsolete IE shim editor snippets that
  still referenced remote frontend assets.
- Remove the obsolete Debian/ installer, unused Laravel/Silverstripe SQL seed dumps
  and upstream olsapp logo files.
- Disable ImunifyAV because its proprietary packages and default cloud data sharing
  conflict with project requirements. Hook 0005 disables existing integration,
  services and scheduled jobs while retaining installed packages and scan data.

- RainLoop webmail (Roundcube only).

### Security
- Disable unpinned optional WordPress plugin/theme downloads before database/network access; remove remote catalogue previews and explain the restriction.
- Disable legacy app installs without a pinned official archive and SHA256 checksum,
  before database creation or network downloads; explain the restriction in the UI.

- Replace Roundcube credential cookies and phpMyAdmin credential URLs with one-minute, purpose-bound, single-use server-side tickets redeemed over verified loopback TLS. Fix phpMyAdmin logout redirects; preserve PHP rejection status codes and clear legacy credential cookies/configuration on upgrades.

- Per-user phpMyAdmin password files are now mode 600; existing ones are fixed by `upgrade.d/0001`.

- olsapp PrestaShop, Drupal and Laravel installers generate random keys and salts instead
  of shipping fixed ones; Laravel installs with `APP_DEBUG=false`.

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
