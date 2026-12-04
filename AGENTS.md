# AGENTS.md — Uberpanel

Instructions for AI coding agents (and humans) working on this repo. Read fully before changing anything.

## What this is
Uberpanel is a GPLv3 fork of OLSPanel: a hosting control panel (Django) for **Debian 12 and 13 only**,
built on OpenLiteSpeed, MariaDB, Postfix/Dovecot, PowerDNS, Pure-FTPd.
Public repo: `UberPanel/uberpanel`. Servers update themselves from its **GitHub Releases**,
so every release you publish is installed on real servers. Treat releasing as production deploy.

## Hard rules
1. **No external fetches** except official upstream sources: Debian mirrors, `repo.litespeed.sh`,
   PyPI, GitHub Releases of this repo, Let's Encrypt/acme.sh, pinned/checksummed official
   application/asset sources and locked Composer dependencies, and vendor repos the user explicitly
   chose (MongoDB, PostgreSQL). Never add a download from olspanel.com, cp.olspanel.com, a CDN, or a
   random URL. Vendor scripts/assets into the repo instead. `scripts/check.sh` fails on olspanel URLs.
2. **No closed-source binaries**, no license checks, no phone-home beyond the documented, opt-out
   install-stats ping (`uberpanel.administraktor.com/api/v1/ping`, disabled by `UBERPANEL_NO_TELEMETRY=1`).
3. **Debian only.** Don't add Ubuntu/CentOS branches. Test on Debian 12 *and* 13.
4. **Keep attribution.** `LICENSE`, `NOTICE` and the upstream credit stay. Don't reuse OLSPanel branding.
5. **Never commit secrets**: private keys, `panel/etc/mysqlPassword`, `db.sqlite3`, `.env`, tokens.
   The release signing key lives only on the maintainer's machine (see Releasing).
6. Shell scripts: LF line endings, `bash -n` clean, idempotent (safe to run twice).
7. Don't merge to `main` with `scripts/check.sh` failing.

## Layout
| Path | Purpose | Installed to |
|---|---|---|
| `panel/` | Django project (`user_management` settings, apps `users`, `whm`, `file_manager`, `api`, `admin_api`) | `/usr/local/olspanel/mypanel` (path kept from upstream) |
| `panel/requirements.txt` | Python deps (Django 5.2 LTS, gunicorn) | venv `/usr/local/uberpanel/venv` |
| `panel/gunicorn.conf.py` | TLS listener, reads `/etc/olspanel/{port,cert.pem,key.pem}` | |
| `installer/panel_db.sql` | Base DB schema + seed data | imported once at install |
| `installer/sql/database_update.sh` | Idempotent schema changes (ALTER/CREATE IF NOT EXISTS) | run on every update |
| `installer/upgrade.d/NNNN-name.sh` | One-shot system migrations, run once per server, in order | |
| `installer/bin/uberpanel-update` | Self-updater (stdlib Python) | `/usr/local/sbin/` |
| `installer/systemd/` | `cp.service` (panel), `uberpanel-update.{service,timer}` | `/etc/systemd/system/` |
| `installer/keys/allowed_signers` | Public key(s) that may sign releases | `/etc/uberpanel/allowed_signers` |
| `scripts/check.sh` | Static checks (CI + release gate) | |
| `scripts/release.sh` | Builds, signs, tags and publishes a release | |
| `VERSION` | Current released version (semver) — only `release.sh` changes it | `<panel>/VERSION` |
| `CHANGELOG.md` | Human changelog — every user-visible change goes under `[Unreleased]` | |

Runtime state on a server (never overwritten by updates): `<panel>/etc/` (except shipped files listed in
`ETC_SHIPPED` in the updater), `<panel>/media/` uploads, `<panel>/modules/`, installed `<panel>/3rdparty/` applications and `<panel>/plugin/` configs, `/etc/olspanel/*`, `/etc/uberpanel/*`.

## Database changes
The schema is **not** managed by Django migrations alone (upstream built it from SQL).
- New column/table → add an idempotent statement to `installer/sql/database_update.sh`
  (`CREATE TABLE IF NOT EXISTS`, `ALTER TABLE ... ADD COLUMN` with errors ignored) **and** update the model.
- Also update `installer/panel_db.sql` so fresh installs match.
- Django-managed apps (`auth`, `sessions`, `social_django`) use normal migrations; the updater runs
  `manage.py migrate --noinput`. `users` migrations are faked to 0005 at install time.
- Never write destructive migrations (DROP/rename) without a data-preserving path; rollback restores
  code, **not** the database.

## System changes (packages, config files, services)
Add a new hook `installer/upgrade.d/NNNN-short-name.sh` (next free 4-digit number). It runs once per server
as root with `PANEL_DIR` and `RELEASE_ROOT` set, and is recorded in `/var/lib/uberpanel/upgrade.d.done`.
It must be idempotent and must not prompt. Mirror the same change in the installer for fresh installs.

## Versioning (SemVer)
- **PATCH** `x.y.Z`: bug/security fixes, no schema or config migration a user would notice.
- **MINOR** `x.Y.0`: features, additive DB changes, new upgrade.d hooks.
- **MAJOR** `X.0.0`: anything breaking (removed features, Debian version dropped, manual steps).
  Auto-update never crosses a major version — users must run `uberpanel-update install` themselves.
- Pre-releases `-alpha.N`, `-beta.N`, `-rc.N` are published as GitHub *pre-releases*; servers only get
  them with `CHANNEL=prerelease` in `/etc/uberpanel/update.conf`.
- `0.x` versions are pre-production; `1.0.0` is the first release declared production-ready.

## Releasing (step by step)
Only release when the maintainer asks for it.
1. All changes merged to `main`; `scripts/check.sh` passes; installs/updates tested in a Debian 12 and a
   Debian 13 VM (see Testing).
2. In `CHANGELOG.md`, rename `## [Unreleased]` content into a new `## [X.Y.Z] - YYYY-MM-DD` section
   (Added/Changed/Fixed/Removed/Security), leave an empty `## [Unreleased]` above it. Commit + push.
3. Dry run: `scripts/release.sh X.Y.Z --dry-run` — builds and verifies `dist/vX.Y.Z/` without tagging.
4. Release: `scripts/release.sh X.Y.Z` — bumps `VERSION`, commits `Release vX.Y.Z`, tags, builds
   `uberpanel-X.Y.Z.tar.gz` via `git archive`, writes `SHA256SUMS`, signs it with the SSH key
   (`ssh-keygen -Y sign -n uberpanel-release`), self-verifies, pushes and runs `gh release create`.
5. Verify: on a test server `uberpanel-update check` shows the new version and `uberpanel-update install`
   succeeds; the panel login loads.

Never edit or re-upload assets of a published release — publish a new patch version instead.
Never delete a tag that servers may have installed.

### Signing key
- Private key: `~/.config/uberpanel/release-signing-key` on the maintainer's machine (override with
  `UBERPANEL_SIGNING_KEY`). It must never enter the repo, CI, or chat logs. Back it up offline.
- Rotation: add the new public key as an extra line in `installer/keys/allowed_signers`, release once
  signed with the **old** key (servers learn the new key), then sign later releases with the new key and
  remove the old line in a following release.
- Lost key: servers can't verify new releases; fix needs a manual `allowed_signers` update on each server.

## Testing
- Static: `scripts/check.sh` (includes shell/Python syntax, forbidden upstream URLs,
  remote frontend loads and vendored-asset checksums). Run before every commit.
- Use disposable Debian 12 **and** 13 QEMU/KVM genericcloud VMs under `~/vms/`,
  bootstrapped with cloud-init and SSH forwarding. Containers do not exercise systemd.
- Fresh source install: `git archive --prefix=src/ HEAD | ssh root@vm 'tar -x -C /root'`,
  then `bash /root/src/install.sh --local /root/src --yes --no-telemetry` on the VM.
- Run `bash /root/src/scripts/smoke-test.sh` as root. It creates a hosting account,
  site/database, mailbox and SSO fixtures; checks services, PHP HTTP/HTTPS, DNS,
  mailbox delivery/IMAP, panel login, both application SSO flows and updater/telemetry
  commands. Require the final summary to report **0 failed**. Do not run on production.
- After smoke fixtures exist, run `scripts/test-olsapp-security.py` with the panel venv
  Python to check handoff/CSRF/account/loopback isolation and private metadata. Also run
  `scripts/test-sso.py`
  (single-use/concurrent/replay/expiry/loopback checks) and `scripts/test-apps.py`
  (WordPress/Laravel/phpBB/Silverstripe installation through authenticated panel HTTP
  requests, including phpBB/Silverstripe administrator login). Silverstripe uses the
  LiteSpeed PHP 8.3 CLI and requires a PHP 8.3+ website.
- For migration 0006, run `scripts/test-sso-schema.py --seed-legacy` **before** migration,
  then migrate and run it without flags. It tests a long legacy token, digest uniqueness,
  repeated migration, old-code writes and fresh-table creation on disposable VMs only.
- Test signed updates by serving `dist/` and release metadata over HTTP and running
  `UBERPANEL_API_URL=... UBERPANEL_RELEASE_URL=... uberpanel-update install X.Y.Z`
  (see updater docstring). Before release, test source installs and updates on both OSes.
  After publishing, test clean `install.sh --prerelease` installs, alpha.1 → alpha.2
  through the signed updater, smoke tests and `uberpanel-update rollback`.
- Over SSH never use `pgrep -f`/`pkill -f`: they can match the SSH command itself.
  Use PID files. Under `pipefail`, avoid `cmd | grep -q`/`cmd | head` SIGPIPE failures;
  capture output first. Use curl/requests with local credentials and CSRF tokens for
  self-signed HTTPS; keep credentials and installer output out of chat logs.

## Updater behaviour (`uberpanel-update`)
`check` → writes `<panel>/etc/update` when newer. `install [VER]` → download, verify signature + sha256,
refuse downgrade (unless `--force`), backup panel dir to `/var/lib/uberpanel/backups/` (keeps 3), rsync code,
pip install, `database_update.sh`, `migrate`, `upgrade.d` hooks, refresh updater/units/signers, restart `cp`,
health check `/login/`; on failure restore backup and restart. `auto` (daily timer) installs same-major
updates only if `AUTO_UPDATE=1`. The panel UI starts installs via `systemd-run` so the restart can't kill it.
Logs: `/var/log/uberpanel/update.log`.

## Helper scripts (`panel/scripts/`)
Shipped with the panel (deployed to `<panel>/scripts/`, refreshed by every update). The panel runs them
locally; never download a script at runtime. `userlimit` and `node-launcher` are open replacements for
upstream's closed binaries (installed to `/usr/local/bin/`); `addons/` holds the PostgreSQL/MongoDB panel
modules plus phpPgAdmin/phpMyMongo zips. PHP extensions come from Debian packages, MongoDB server from
MongoDB's official apt repo.

## Open backlog (keep this list current)
- Enable the disabled legacy application installers only after pinning/checksumming
  their official sources (beyond WordPress, Laravel,
  Silverstripe and phpBB), including the disabled optional plugin/theme downloads.
- Remove legacy inline scripts/event handlers/styles so CSP can drop unsafe-inline.
- Finish the nine bounce-animation accessibility findings and reduced-motion review.
- Complete olsapp security review beyond normalized route/CGI dispatch (covered by
  test-olsapp-security.py), including application filesystem operations.
- Test MongoDB release-series upgrades explicitly; never change an existing release series automatically.
