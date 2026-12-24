#!/usr/bin/env bash
# Prints the Bazel flags that give a device build the Axiom API token remote logging sends with, one
# a line, for `just phone-install` and `just phone-install-release` to add to theirs: the token as
# --define=axiom_ingest_token (Apps/MigraineTracker/remote_logging_infoplist.bzl), from
# HEADFRONT_AXIOM_INGEST_TOKEN in the environment (the deploy workflow's secret), else the login
# Keychain's generic password `headfront-axiom-ingest-token` for this user, which `just axiom-token`
# stores. With the token, the build also sends no events to the Build Event Service, whose copy of
# the command line keeps a --define as it is, and uploads nothing it builds to the remote cache, as
# the app's Info.plist holds the token. Prints nothing when neither holds a token: the app
# then sends nothing, and the build is as it was. Never prints the token anywhere else, and never
# fails.
#
# usage: axiom-flags.sh
set -uo pipefail

account=${USER:-$(id -un)}
token=${HEADFRONT_AXIOM_INGEST_TOKEN:-}
if [[ -z "$token" ]]; then
    token=$(security find-generic-password -w -s headfront-axiom-ingest-token -a "$account" 2>/dev/null) || exit 0
fi
[[ -n "$token" ]] || exit 0
printf '%s\n' "--define=axiom_ingest_token=$token" "--bes_backend=" "--remote_upload_local_results=false"
