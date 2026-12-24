#!/usr/bin/env bash
# Prints the Bazel flags that give a device build the Axiom API token remote logging sends with, one
# a line, for `just phone-install` and `just phone-install-release` to add to theirs: the token as
# --define=axiom_ingest_token (Apps/MigraineTracker/remote_logging_infoplist.bzl), from
# HEADFRONT_AXIOM_INGEST_TOKEN in the environment (the deploy workflow's secret), else the login
# Keychain's generic password `headfront-axiom-ingest-token` for this user, which `just axiom-token`
# stores. The build streams to BuildBuddy and uploads to its cache as any other does, though its
# command line and the app's Info.plist hold the token: the token is an ingest-only key built into
# every copy of the app anyone installs, so the owner's private BuildBuddy holds no more than they
# do, and every TestFlight build after the first fetches what didn't change rather than compiling
# all of it again. Prints nothing when neither holds a token: the app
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
printf '%s\n' "--define=axiom_ingest_token=$token"
