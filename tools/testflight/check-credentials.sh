#!/usr/bin/env bash
# Checks, before `just testflight` builds anything, that what fastlane needs is there: the App Store
# Connect API key (`just asc-key`: headfront-asc-key-id, headfront-asc-issuer-id and
# headfront-asc-key-p8, the .p8 base64-encoded), and the contact Beta App Review calls
# (`just beta-contact`: headfront-beta-contact-first-name, -last-name, -email and -phone). Each is
# read from the environment variable named by its service in capitals with underscores
# (HEADFRONT_ASC_KEY_ID, HEADFRONT_BETA_CONTACT_FIRST_NAME, ...), as the deploy workflow gives them,
# and otherwise from the login Keychain's generic password of that service for this user. Prints
# nothing and succeeds when all are there; otherwise prints one line naming the recipe that stores
# what is missing, and fails. Never prints a value.
#
# usage: check-credentials.sh
set -uo pipefail

account=${USER:-$(id -un)}

variable() {
    tr 'a-z-' 'A-Z_' <<<"$1"
}

stored() {
    local name value
    name=$(variable "$1")
    [[ -n "${!name:-}" ]] && return 0
    value=$(security find-generic-password -w -s "$1" -a "$account" 2>/dev/null) || return 1
    [[ -n "$value" ]]
}

for service in headfront-asc-key-id headfront-asc-issuer-id headfront-asc-key-p8; do
    stored "$service" || {
        echo "No App Store Connect API key in the Keychain ($service is missing, and $(variable "$service") isn't set): run just asc-key first." >&2
        exit 1
    }
done

for field in first-name last-name email phone; do
    service="headfront-beta-contact-$field"
    stored "$service" || {
        echo "No Beta App Review contact in the Keychain ($service is missing, and $(variable "$service") isn't set): run just beta-contact first." >&2
        exit 1
    }
done
