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
# An app that embeds others (a watch app) names their bundle identifiers after the entitlements file.
# The scheme's build signs them too, and each must then have a profile that holds the iPhone, its own
# or the wildcard, as signing-profile.sh picks it; one without says which profile to make, and how.
#
# usage: provision-iphone.sh <xcodeproj> <scheme> <bundle identifier> [udid] [entitlements file] [embedded bundle identifier...]
set -euo pipefail

project=$1
scheme=$2
identifier=$3
udid=${4:-}
entitlements=${5:-}
embedded=("${@:6}")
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

# The profile that signs each of them for this iPhone, by name, as signing-profile.sh picks it,
# granting the entitlements file given after the bundle identifier, if any.
profile_name() {
    local kind
    kind=$(bash "$(dirname "$0")/signing-profile.sh" "$1" "$udid" "${2:-}" 2>/dev/null) || return 1
    [[ "$kind" == app ]] && echo "iOS Team Provisioning Profile: $1" || echo 'iOS Team Provisioning Profile: *'
}

if name=$(profile_name "$identifier" "$entitlements"); then
    missing=()
    for each in ${embedded[@]+"${embedded[@]}"}; do
        if embedded_name=$(profile_name "$each"); then
            echo "The provisioning profile \"$embedded_name\" signs $each."
        else
            missing+=("$each")
        fi
    done
    if ((${#missing[@]} == 0)); then
        echo "The provisioning profile \"$name\" includes this iPhone ($udid). Next: just phone-install"
        exit 0
    fi
    echo "The provisioning profile \"$name\" includes this iPhone ($udid), but what the app embeds has none:" >&2
    for each in "${missing[@]}"; do
        echo "  $each needs \"iOS Team Provisioning Profile: $each\" (or the team's \"iOS Team Provisioning Profile: *\") with this iPhone in it." >&2
    done
    echo "Open $project, pick the $scheme scheme and this iPhone, and build once (Product > Build) with Signing & Capabilities set to automatically manage signing for team $team: Xcode makes the profile for each target it builds. Then run just phone-provision again." >&2
    exit 1
fi

grep -qi "developer mode" "$log" && developer_mode_off
echo "xcodebuild said:" >&2
{ grep -E "error:" "$log" || tail -10 "$log"; } | head -10 >&2
granting=
[[ -n "$entitlements" ]] && granting=" and grants the app's entitlements"
echo "No provisioning profile includes this iPhone ($udid)$granting yet. Open $project, pick the $scheme scheme and your iPhone, and check Signing & Capabilities for what Xcode needs." >&2
exit 1
