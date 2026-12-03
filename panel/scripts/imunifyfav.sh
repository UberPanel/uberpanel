#!/usr/bin/env bash
# Kept so older panel integrations fail clearly without downloading a deployer.
set -euo pipefail
echo 'ImunifyAV is disabled: its proprietary packages and cloud data sharing do not meet UberPanel requirements.' >&2
exit 2
