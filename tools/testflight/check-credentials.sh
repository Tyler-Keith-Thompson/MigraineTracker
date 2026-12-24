#!/usr/bin/env bash
# Checks, before `just testflight` builds anything, that what fastlane needs from the login Keychain
# is there: the App Store Connect API key (`just asc-key`: the generic passwords headfront-asc-key-id,
# headfront-asc-issuer-id and headfront-asc-key-p8, the .p8 base64-encoded, for this user), and the
# contact Beta App Review calls (`just beta-contact`: headfront-beta-contact-first-name, -last-name,
# -email and -phone, each of which HEADFRONT_BETA_CONTACT_FIRST_NAME, ..._LAST_NAME, ..._EMAIL or
# ..._PHONE in the environment can stand in for). Prints nothing and succeeds when all are there;
# otherwise prints one line naming the recipe that stores what is missing, and fails. Never prints a
# value.
#
# usage: check-credentials.sh
set -uo pipefail

account=${USER:-$(id -un)}

stored() {
    local value
    value=$(security find-generic-password -w -s "$1" -a "$account" 2>/dev/null) || return 1
    [[ -n "$value" ]]
}

for service in headfront-asc-key-id headfront-asc-issuer-id headfront-asc-key-p8; do
    stored "$service" || {
        echo "No App Store Connect API key in the Keychain ($service is missing): run just asc-key first." >&2
        exit 1
    }
done

for field in first-name last-name email phone; do
    variable="HEADFRONT_BETA_CONTACT_$(tr 'a-z-' 'A-Z_' <<<"$field")"
    [[ -n "${!variable:-}" ]] && continue
    stored "headfront-beta-contact-$field" || {
        echo "No Beta App Review contact in the Keychain (headfront-beta-contact-$field is missing): run just beta-contact first." >&2
        exit 1
    }
done
