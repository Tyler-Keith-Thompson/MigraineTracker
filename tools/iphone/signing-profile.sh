#!/usr/bin/env bash
# Prints which development profile signs the app for this iPhone, as Apps/MigraineTracker/BUILD.bazel's
# signing_profile define takes it: `app` for "iOS Team Provisioning Profile: <bundle identifier>",
# `wildcard` for "iOS Team Provisioning Profile: *". Xcode's automatic signing makes the first, but
# signs with the second instead when the team already has it and the app needs no capability, so
# either can be the one that holds the iPhone. The bundle identifier's comes first when both do.
# Given the app's entitlements file, a profile counts only when it grants every entitlement in it:
# a capability such as HealthKit needs the bundle identifier's profile, made after the capability
# was added, and the wildcard profile never grants one. Fails, saying so, when no profile does.
#
# The phone recipes ask it for the iPhone app and, when the app embeds a watch app, once more for
# that (<bundle identifier>.watchkitapp), whose profile Xcode picks on its own: an iPhone app with a
# capability gets its own profile while a watch app without one takes the wildcard. That answer is
# the watch app's watch_signing_profile define. Xcode's team profiles hold every
# device the team registered, so one that includes the iPhone is current for the paired watch too.
#
# usage: signing-profile.sh <bundle identifier> [udid] [entitlements file]
set -euo pipefail

identifier=$1
udid=${2:-}
entitlements=${3:-}
[[ -n "$udid" ]] || udid=$(bash "$(dirname "$0")/connected-iphone.sh")

# Whether the decoded profile on standard input grants every entitlement in the app's file: each key,
# with the same value, a list holding every item of the app's list, or "*", which a development
# profile grants for iCloud's services (com.apple.developer.icloud-services) whatever the app lists.
grants_entitlements() {
    [[ -z "$entitlements" ]] && return 0
    python3 -I -c '
import plistlib, sys
wanted = plistlib.load(open(sys.argv[1], "rb"))
granted = plistlib.loads(sys.stdin.buffer.read()).get("Entitlements", {})
def grants(key, value):
    if key not in granted:
        return False
    if granted[key] == "*":
        return True
    if isinstance(value, list):
        return isinstance(granted[key], list) and all(item in granted[key] for item in value)
    return granted[key] == value
sys.exit(0 if all(grants(key, value) for key, value in wanted.items()) else 1)
' "$entitlements"
}

found=
for profile in "$HOME"/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*.mobileprovision \
    "$HOME"/Library/MobileDevice/Provisioning\ Profiles/*.mobileprovision; do
    [[ -f "$profile" ]] || continue
    plist=$(security cms -D -i "$profile" 2>/dev/null) || continue
    case $(plutil -extract Name raw - <<<"$plist" 2>/dev/null) in
        "iOS Team Provisioning Profile: $identifier") kind=app ;;
        "iOS Team Provisioning Profile: *") kind=wildcard ;;
        *) continue ;;
    esac
    plutil -extract ProvisionedDevices json -o - - <<<"$plist" 2>/dev/null | grep -q "\"$udid\"" || continue
    grants_entitlements <<<"$plist" || continue
    [[ "$kind" == app ]] && { echo app; exit 0; }
    found=wildcard
done

[[ -n "$found" ]] && { echo "$found"; exit 0; }
if [[ -n "$entitlements" ]]; then
    echo "No provisioning profile includes this iPhone ($udid) and grants the app's entitlements ($entitlements). Run just phone-provision first." >&2
else
    echo "Neither \"iOS Team Provisioning Profile: $identifier\" nor \"iOS Team Provisioning Profile: *\" is on this Mac with this iPhone in it." >&2
    echo "No provisioning profile includes this iPhone ($udid). Run just phone-provision first." >&2
fi
exit 1
