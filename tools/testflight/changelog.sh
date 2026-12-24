#!/usr/bin/env bash
# Prints TestFlight's "What to Test" for the next upload, for `just testflight`: what changed since
# the latest `testflight/<number>` tag, in a tester's words. changelog.py says how.
#
# usage: changelog.sh [repository]
set -euo pipefail
exec python3 -I "$(dirname "${BASH_SOURCE[0]}")/changelog.py" "${1:-.}"
