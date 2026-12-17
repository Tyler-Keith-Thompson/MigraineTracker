#!/usr/bin/env bash
# Has Xcode's automatic signing register the iPhone and make or update a development provisioning
# profile for the app, then checks that a profile includes the iPhone (signing-profile.sh), for
# `just phone-provision`: once per Mac, and again for each new iPhone. Xcode makes the bundle
# identifier's profile, or uses the team's wildcard one when the team has it and the app needs no
# capability; Bazel's device builds sign with whichever holds the iPhone
# (Apps/MigraineTracker/BUILD.bazel).
#
# The team is DEVELOPMENT_TEAM when it is set, else the team of the first Apple Development
# certificate in the Keychain (the one Xcode makes once you sign in under Settings > Accounts).
# Nothing in the repository names it.
#
# The generated project carries the app's entitlements (CODE_SIGN_ENTITLEMENTS), so automatic
# signing turns each capability in them, such as HealthKit, on for the App ID and puts it in the
# profile it makes. Given the entitlements file, the profile found afterwards must grant them, which
# rules out the wildcard profile for an app with a capability.
#
# usage: provision-iphone.sh <xcodeproj> <scheme> <bundle identifier> [udid] [entitlements file]
set -euo pipefail

project=$1
scheme=$2
identifier=$3
udid=${4:-}
entitlements=${5:-}
[[ -n "$udid" ]] || udid=$(bash "$(dirname "$0")/connected-iphone.sh")

developer_mode_off() {
    echo "Developer Mode is off on this iPhone ($udid). Turn it on in Settings > Privacy & Security > Developer Mode, let the iPhone restart, then run just phone-provision again." >&2
    exit 1
}

# Developer Mode first: with it off, xcodebuild fails in a way that says little.
list=$(mktemp)
log=$(mktemp)
trap 'rm -f "$list" "$log"' EXIT
xcrun devicectl list devices --json-output "$list" >/dev/null
mode=$(python3 -I -c '
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
print(next((d.get("deviceProperties", {}).get("developerModeStatus", "") for d in devices
            if d["hardwareProperties"].get("udid") == sys.argv[2]), ""))
' "$list" "$udid")
[[ "$mode" == disabled ]] && developer_mode_off

team=${DEVELOPMENT_TEAM:-}
if [[ -z "$team" ]]; then
    team=$(security find-certificate -c "Apple Development" -p 2>/dev/null |
        openssl x509 -noout -subject -nameopt multiline 2>/dev/null |
        sed -n 's/^ *organizationalUnitName *= *//p' | head -1) || true
fi
[[ -n "$team" ]] || {
    echo "No development team: sign in to your Apple account in Xcode (Settings > Accounts), or set DEVELOPMENT_TEAM to your team ID." >&2
    exit 1
}

# The generated project leaves signing to Bazel, so signing is allowed just for this; the build
# needn't succeed, only the profile Xcode makes on the way.
xcodebuild -project "$project" -scheme "$scheme" -destination "id=$udid" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$team" build >"$log" 2>&1 || true

if kind=$(bash "$(dirname "$0")/signing-profile.sh" "$identifier" "$udid" "$entitlements" 2>/dev/null); then
    [[ "$kind" == app ]] && name=$identifier || name='*'
    echo "The provisioning profile \"iOS Team Provisioning Profile: $name\" includes this iPhone ($udid). Next: just phone-install"
    exit 0
fi

grep -qi "developer mode" "$log" && developer_mode_off
echo "xcodebuild said:" >&2
{ grep -E "error:" "$log" || tail -10 "$log"; } | head -10 >&2
granting=
[[ -n "$entitlements" ]] && granting=" and grants the app's entitlements"
echo "No provisioning profile includes this iPhone ($udid)$granting yet. Open $project, pick the $scheme scheme and your iPhone, and check Signing & Capabilities for what Xcode needs." >&2
exit 1
