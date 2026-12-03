# Uberpanel

Self-hosted web hosting control panel for **Debian 12 and 13**, built on OpenLiteSpeed.
A GPLv3 fork of [OLSPanel](https://github.com/osmanfc/olspanel), maintained by administrakt0r ([UberPanel](https://github.com/UberPanel)). See `NOTICE`.

> Status: **work in progress — not ready for production.**

## Goals
- Fully self-hosted: no license server, no phone-home to third parties, no closed binaries.
  Packages come only from official sources (Debian, LiteSpeed repo, PyPI).
- Debian 12/13 only.
- One-command install.
- Anonymous install statistics sent to the maintainer's server, **opt-out** with `UBERPANEL_NO_TELEMETRY=1`
  (disclosed at install time).

## Layout
| Path | |
|---|---|
| `panel/` | Django control panel source |
| `installer/` | Config templates and DB schema used by the installer |
| `install.sh`, `Debian/` | Installer (being rewritten) |

## License
GPL-3.0 — see `LICENSE` and `NOTICE`.
