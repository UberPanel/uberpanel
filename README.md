# UberPanel

Self-hosted hosting control panel for **Debian 12 and 13**, built on Django,
OpenLiteSpeed, MariaDB, Postfix/Dovecot and PowerDNS. A GPLv3 fork of
[OLSPanel](https://github.com/osmanfc/olspanel), maintained by
[UberPanel](https://github.com/UberPanel). See [NOTICE](NOTICE).

**Alpha software: not declared production-ready.**

## Install

Use a fresh Debian 12 or 13 server with root access, at least **1 GB RAM and
8 GB free disk**, and working DNS/network access to official package sources.
Allow more space for websites, mail, backups and optional databases. The current
VM acceptance tests use amd64; the bootstrap also accepts aarch64.

As root, install the latest stable signed release:

```bash
curl -fsSL https://raw.githubusercontent.com/UberPanel/uberpanel/main/install.sh | bash
```

During the alpha series, use the prerelease channel explicitly:

```bash
curl -fsSL https://raw.githubusercontent.com/UberPanel/uberpanel/main/install.sh | bash -s -- --prerelease
```

The bootstrap verifies release signatures and SHA256 checksums. Every install
generates its own passwords, TLS certificate and application secrets. The final
panel URL and initial credentials are saved to `/root/uberpanel-credentials.txt`
(mode 600). The panel initially uses a self-signed TLS certificate.

Options include `--port 8443`, `--php "82 83 84"`, `--version 0.1.0-alpha.2`,
`--yes` and `--no-telemetry`. Existing servers use `uberpanel-update` rather
than rerunning the installer. Compatibility paths `/usr/local/olspanel` and
`/etc/olspanel`, and the `olspanel` command alias, remain supported.

## Ports

The installer configures UFW for the existing SSH port and these services:

| Service | Incoming ports |
|---|---|
| Panel HTTPS | Random TCP port 2000–9999, or `--port` |
| Websites | TCP 80/443; UDP 443 |
| DNS | TCP/UDP 53 |
| Mail | TCP 25, 110, 143, 465, 587, 993, 995 |
| FTP | TCP 21 and passive range 40110–40210 |

Open the same ports in your provider's firewall. OpenLiteSpeed WebAdmin port
7080 stays closed; use an SSH tunnel. Database services listen locally.

## Telemetry and opt-out

By default, the installer sends an anonymous install ping and enables a periodic
heartbeat to `https://uberpanel.administraktor.com/api/v1/ping`. Payload fields
are a random install ID, event, panel/Debian versions, architecture, CPU count,
RAM and counts of websites/users. It does not send domains, email addresses,
credentials or website content. During installation, the same service's `/api/v1/ip`
endpoint can identify the public IPv4 address. With telemetry disabled, it is not queried.

Disable telemetry at install time with `--no-telemetry` or the documented environment
variable (place it on `bash`, which runs the installer):

```bash
curl -fsSL https://raw.githubusercontent.com/UberPanel/uberpanel/main/install.sh | UBERPANEL_NO_TELEMETRY=1 bash -s -- --prerelease
```

After installation, set `TELEMETRY=0` in `/etc/uberpanel/telemetry.conf` and run
`systemctl disable --now uberpanel-telemetry.timer`. To inspect the payload locally,
use `uberpanel-telemetry heartbeat --dry-run`.

MongoDB series changes require a separate administrator command and downtime.
See [supported paths, backups and recovery limits](docs/mongodb-upgrades.md).
Debian 13 remains on its existing 9.0 series; its unsupported 8.x source is refused.

## Updates and testing

`uberpanel-update check` checks for updates; `uberpanel-update install` installs
and verifies a signed release. Set `CHANNEL=prerelease` in
`/etc/uberpanel/update.conf` to receive alpha/beta/RC releases. Automatic same-major
updates additionally require `AUTO_UPDATE=1`. `uberpanel-update rollback` restores
the previous panel backup; database changes and system hooks are not reversed.

Run `scripts/check.sh` before committing. Full acceptance tests require disposable
Debian VMs with systemd: `bash scripts/smoke-test.sh` provisions test hosting/mail
fixtures and must report **0 failed**. See [AGENTS.md](AGENTS.md#testing) for details.

## Layout and license

| Path | Purpose |
|---|---|
| `panel/` | Django panel and bundled local frontend assets |
| `installer/` | System configuration, pinned webapps, SQL and upgrade hooks |
| `install.sh` | Signed-release bootstrap |
| `scripts/` | Static checks, VM acceptance tests and release tooling |

GPL-3.0; see [LICENSE](LICENSE) and [NOTICE](NOTICE). Third-party bundled assets
retain their own licenses and provenance manifests. ImunifyAV is disabled because
its proprietary packages conflict with project requirements. MongoDB's optional server add-on uses its official signed repositories: 8.0 on
Debian 12 and 9.0 on Debian 13 (amd64). PostgreSQL uses Debian's packages.
