#!/usr/bin/env python3
"""Checks, before `just testflight` builds and uploads, that the CloudKit container's Production
schema holds every record type, field and index its Development schema holds.

TestFlight builds use Production, where nothing is added on its own; development builds use
Development, where CloudKit adds each record type and field as the app first saves it. So
Development holds what the app saves, and a Production schema behind it fails every tester's sync.

It exports both schemas with `xcrun cktool export-schema` and compares them: each record type, each
field's name and type, and each index (QUERYABLE, SORTABLE, SEARCHABLE) Development has must be in
Production. What Production holds beyond that is fine, as a schema deployed there can't be removed.

The management token (CloudKit Console, the container, Tokens & Keys) is read from
HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN, as the deploy workflow gives it, and otherwise from the login
Keychain's generic password headfront-cloudkit-management-token for this user (`just
cloudkit-token`). It reaches cktool only as CLOUDKIT_MANAGEMENT_TOKEN in its environment, never in
its arguments, and is never printed. With no token it prints one line saying the check was skipped
and succeeds, so a run without one still uploads.

The team is DEVELOPMENT_TEAM when it is set, else the organizational unit of the Keychain's Apple
Distribution certificate (the one fastlane's certificates lane fetches, or the workflow imports),
else of its Apple Development certificate.

Exits 0 when Production is current or the check is skipped; 1, with what is missing, when Production
is behind; 2 when the check couldn't run (the token refused, CloudKit unreachable, no team, a schema
that can't be read).

usage: check-cloudkit-schema.py
"""

import getpass
import os
import re
import subprocess
import sys
import tempfile

# The container both the entitlements (Apps/MigraineTracker) and the code (CloudSync, KeySharing) name.
CONTAINER = "iCloud.io.github.tyler-keith-thompson.migrainetracker"
SERVICE = "headfront-cloudkit-management-token"
VARIABLE = "HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN"
INDEXES = ("QUERYABLE", "SORTABLE", "SEARCHABLE")
DEPLOY = "Deploy the CloudKit schema to Production in the CloudKit Console (https://icloud.developer.apple.com, the container, Schema, Deploy Schema Changes), then run this again."
# Words cktool and CloudKit's web service use for a token they won't take.
REFUSED = re.compile(r"401|403|unauthori[sz]ed|not authori[sz]ed|authenticat|forbidden|invalid.{0,20}token|token.{0,40}(invalid|expired|revoked)", re.IGNORECASE)


class CheckFailed(Exception):
    """A reason the check couldn't run, said in one line."""


def token():
    value = os.environ.get(VARIABLE, "")
    if value:
        return value
    account = os.environ.get("USER") or getpass.getuser()
    result = subprocess.run(["security", "find-generic-password", "-w", "-s", SERVICE, "-a", account], capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 else ""


def team():
    if os.environ.get("DEVELOPMENT_TEAM"):
        return os.environ["DEVELOPMENT_TEAM"]
    for certificate in ("Apple Distribution", "Apple Development"):
        pem = subprocess.run(["security", "find-certificate", "-c", certificate, "-p"], capture_output=True, text=True)
        if pem.returncode != 0 or not pem.stdout.strip():
            continue
        subject = subprocess.run(["openssl", "x509", "-noout", "-subject", "-nameopt", "multiline"], input=pem.stdout, capture_output=True, text=True)
        match = re.search(r"^\s*organizationalUnitName\s*=\s*(\S+)", subject.stdout, re.MULTILINE)
        if match:
            return match.group(1)
    raise CheckFailed("No development team for the CloudKit schema check: set DEVELOPMENT_TEAM to your team ID, or put the Apple Distribution certificate in the Keychain (bundle exec fastlane certificates).")


def export(environment, team_id, secret):
    with tempfile.TemporaryDirectory() as scratch:
        output = os.path.join(scratch, "schema.ckdb")
        result = subprocess.run(
            ["xcrun", "cktool", "export-schema", "--team-id", team_id, "--container-id", CONTAINER, "--environment", environment, "--output-file", output],
            env={**os.environ, "CLOUDKIT_MANAGEMENT_TOKEN": secret},
            capture_output=True,
            text=True,
        )
        said = " ".join((result.stderr + " " + result.stdout).replace(secret, "<token>").split())
        if result.returncode != 0:
            if REFUSED.search(said):
                raise CheckFailed(f"CloudKit refused the management token exporting the {environment} schema ({said}): make a new one in the CloudKit Console (the container, Tokens & Keys, Management Token) and store it with just cloudkit-token, or update {VARIABLE} with just ci-secrets.")
            raise CheckFailed(f"cktool couldn't export the {environment} CloudKit schema ({said or f'exit {result.returncode}'}): check the network and the management token, then run this again.")
        try:
            with open(output, encoding="utf-8") as file:
                return file.read()
        except OSError:
            raise CheckFailed(f"cktool exported no {environment} CloudKit schema file.") from None


def record_types(schema):
    """Each record type's fields, by name: {type: {field: (field type, {indexes})}}."""
    types = {}
    fields = None
    for line in schema.splitlines():
        line = line.strip()
        start = re.match(r'RECORD\s+TYPE\s+"?([^"\s(]+)"?\s*\(', line)
        if start:
            fields = types.setdefault(start.group(1), {})
            line = line[start.end():].strip()
        if fields is None or not line:
            continue
        if line.startswith(")"):
            fields = None
            continue
        if line.upper().startswith("GRANT"):
            continue
        # A field is its name, its type (STRING, LIST<INT64>, ENCRYPTED BYTES, ...) and its indexes.
        field = re.match(r'"?([^"\s,]+)"?\s+(.*?),?$', line)
        if field:
            words = re.sub(r"\s*([<>])\s*", r"\1", field.group(2)).split()
            kind = [word for word in words if word not in INDEXES]
            fields[field.group(1)] = (" ".join(kind), set(words) & set(INDEXES))
    return types


def missing(development, production):
    lines = []
    for name in sorted(development):
        if name not in production:
            lines.append(f"record type {name}")
            continue
        for field, (kind, indexes) in sorted(development[name].items()):
            if field not in production[name]:
                lines.append(f"field {name}.{field} ({kind})")
            elif production[name][field][0] != kind:
                lines.append(f"field {name}.{field} is {production[name][field][0]} in Production, {kind} in Development")
            else:
                for index in sorted(indexes - production[name][field][1]):
                    lines.append(f"index {index} on {name}.{field}")
    return lines


def main():
    secret = token()
    if not secret:
        print(f"Skipped the CloudKit Production schema check: no management token ({VARIABLE} isn't set and the Keychain has no {SERVICE}; just cloudkit-token stores one).")
        return 0
    try:
        team_id = team()
        development = record_types(export("development", team_id, secret))
        production = record_types(export("production", team_id, secret))
        if not development:
            raise CheckFailed("The Development CloudKit schema cktool exported holds no record type this check can read, so it can't tell whether Production is current.")
    except CheckFailed as failure:
        print(str(failure), file=sys.stderr)
        return 2
    behind = missing(development, production)
    if behind:
        print(f"The CloudKit Production schema of {CONTAINER} lacks what Development has, so TestFlight builds couldn't sync:", file=sys.stderr)
        for line in behind:
            print(f"  - {line}", file=sys.stderr)
        print(DEPLOY, file=sys.stderr)
        return 1
    print(f"The CloudKit Production schema has every record type, field and index Development has ({len(development)} record types).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
