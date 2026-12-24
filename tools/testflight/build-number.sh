#!/usr/bin/env bash
# Prints the build number (CFBundleVersion) for the next TestFlight upload, for `just testflight`:
# the UTC time as YYYYMMDDHHMM, or, when a `testflight/<number>` tag in the repository already holds
# that number or a later one (two uploads in a minute, or a clock set back), one more than the
# highest. App Store Connect refuses a build number it has seen for the version, so each upload's is
# greater than every earlier one's.
#
# usage: build-number.sh [repository]
set -euo pipefail

repository=${1:-.}
now=$(date -u +%Y%m%d%H%M)
highest=$(git -C "$repository" tag --list 'testflight/*' |
    sed -n 's|^testflight/\([0-9][0-9]*\)$|\1|p' | sort -n | tail -1)
if [[ -n "$highest" && "$highest" -ge "$now" ]]; then
    echo $((highest + 1))
else
    echo "$now"
fi
