PROJECT_ROOT := justfile_directory()
BAZEL := "bazel"

# Optimized builds use a separate output base: switching --compilation_mode changes the
# configuration, and sharing a base with debug builds would discard the analysis cache on every
# switch (which .bazelrc refuses). Each checkout gets its own, so two never wait on one server's
# lock or overwrite each other's outputs. It sits in Bazel's output user root under a 32-digit hex
# name like the debug base's, where tools/sweep-output-bases deletes it once its checkout is gone.
BAZEL_RELEASE_OUTPUT_BASE := cache_directory() / "bazel" / ("_bazel_" + env("USER", "root")) / replace_regex(sha256(PROJECT_ROOT + ":release"), '^(.{32}).*$', '$1')
# CI sets HEADFRONT_SHARED_OUTPUT_BASE=1: there the release build runs once, after the tests, with no
# debug analysis left to keep, and a second output base would start a second server and set up
# every external repository again on a 3-core runner.
BAZEL_RELEASE := if env("HEADFRONT_SHARED_OUTPUT_BASE", "") == "1" { "bazel" } else { "bazel --output_base=" + BAZEL_RELEASE_OUTPUT_BASE }

# `just resolve` runs SwiftPM through Xcode's default toolchain. A development snapshot selected
# through TOOLCHAINS (or first on PATH via swiftly) can fail to read the SDK.
SWIFT := "env -u TOOLCHAINS xcrun --toolchain default swift"

[doc('Build everything (default)')]
all: build

[doc('Build every target')]
build:
    {{BAZEL}} build //...

# `//...` leaves out what is tagged `manual`: the UI tests and the simulator tests' host apps, whose
# code only they reach, as it builds for a simulator alone. Naming them builds only their lint reports.
[doc('SwiftLint and a11y-check over every first-party target (tools/lint.bzl)')]
lint:
    manual=$({{BAZEL}} query 'attr(tags, "\bmanual\b", kind("(_application|_ui_test) rule", //...))') && {{BAZEL}} build //... $manual --config=lint

[doc('Lint, then run every test: the simulator tests boot the simulator .bazelrc names')]
test: lint
    {{BAZEL}} test //...

[doc('Launch the app in the simulator')]
run:
    {{BAZEL}} run //Apps/MigraineTracker

# Xcode's swift, not whichever toolchain is first on PATH: the script needs only macOS's frameworks.
[doc("Redraw the app icon's light, dark and tinted PNGs from tools/app_icon/draw-app-icon.swift")]
app-icon:
    xcrun swift tools/app_icon/draw-app-icon.swift Apps/MigraineTracker/AppIcon.icon/Assets

[doc('Draw the App Store product page header (3840 x 1646, no alpha) into fastlane/header')]
app-header:
    mkdir -p fastlane/header
    xcrun swift tools/app_icon/draw-app-header.swift fastlane/header/AppStoreHeader.png

[doc("The XCUITest smoke tests: the built app in the iPhone and iPad simulators, and Siri's phrases in Spotlight (never cached)")]
smoke:
    {{BAZEL}} test //Apps/MigraineTrackerSmokeTests //Apps/MigraineTrackerSmokeTests:MigraineTrackerSmokeTestsIPad //Apps/MigraineTrackerSmokeTests:MigraineTrackerSpotlightTests

[doc('Launch the Apple Watch app in the watch simulator, without the iPhone app')]
run-watch:
    {{BAZEL}} run //Apps/MigraineTrackerWatch

[doc("The watch app's launch check: a test hosted in it, in the watch simulator (never cached)")]
watch-smoke:
    {{BAZEL}} test //Apps/MigraineTrackerWatchLaunchTests --nocache_test_results

# Recording sets test environment variables, which changes the configuration, so this one command
# lets Bazel discard its analysis cache.
[doc('Re-record every snapshot reference into the workspace, after a change to how a screen looks')]
record-snapshots:
    {{BAZEL}} test //... --allow_analysis_cache_discard --nocache_test_results --test_env=SNAPSHOT_TESTING_RECORD=all --test_env=SNAPSHOT_REFERENCE_ROOT="$PWD"

# Where the App Store listing's screenshots go, which fastlane deliver uploads (`just
# app-store-metadata`): one folder a language.
APP_STORE_SCREENSHOTS := PROJECT_ROOT / "fastlane/screenshots/en-US"

# Tests/RootFeatureTests/AppStoreScreenshots.swift draws each screen from sample data at the sizes
# App Store Connect takes, as the snapshot tests draw them, into the directory the test environment
# names; without it that suite is skipped. The configuration changes as recording's does, so the
# analysis cache may be discarded, and the ordinary one is analysed again afterwards.
[doc('Draw the App Store screenshots (6.9-inch iPhone, 13-inch iPad) from sample data into fastlane/screenshots/en-US')]
app-store-screenshots:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{PROJECT_ROOT}}
    rm -rf "{{APP_STORE_SCREENSHOTS}}"
    mkdir -p "{{APP_STORE_SCREENSHOTS}}"
    restore() { {{BAZEL}} build --nobuild --allow_analysis_cache_discard //Tests/RootFeatureTests >/dev/null 2>&1 || true; }
    trap restore EXIT
    {{BAZEL}} test //Tests/RootFeatureTests --allow_analysis_cache_discard --nocache_test_results \
        --test_filter=AppStoreScreenshots --test_env=APP_STORE_SCREENSHOTS_DIR="{{APP_STORE_SCREENSHOTS}}" --test_output=errors
    ls "{{APP_STORE_SCREENSHOTS}}"/*.png >/dev/null 2>&1 || { echo "No screenshots were drawn: see the test log above." >&2; exit 1; }
    for image in "{{APP_STORE_SCREENSHOTS}}"/*.png; do
        echo "$(basename "$image"): $(sips -g pixelWidth -g pixelHeight "$image" | awk '/pixel/ {printf "%s ", $2}')"
    done

# The app's bundle identifier, which names its provisioning profile: bundle_id in
# Apps/MigraineTracker/BUILD.bazel. Without a capability it signs with the team's wildcard profile; an
# app with a capability needs a prefix of your own (AGENTS.md, App).
PHONE_BUNDLE_ID := "io.github.tyler-keith-thompson.migrainetracker"
# The app's entitlements (HealthKit): the profile that signs it must grant each, which the wildcard
# profile never does.
PHONE_ENTITLEMENTS := PROJECT_ROOT / "Apps/MigraineTracker/MigraineTracker.entitlements"

[doc("Have Xcode's automatic signing register the connected iPhone (or the one with this UDID) and make the app's provisioning profile: once, and again for each new iPhone")]
phone-provision udid="":
    bash {{PROJECT_ROOT}}/scripts/generate-xcodeproj.sh --no-open
    bash {{PROJECT_ROOT}}/tools/iphone/provision-iphone.sh {{PROJECT_ROOT}}/xcode/MigraineTracker.xcodeproj MigraineTracker {{PHONE_BUNDLE_ID}} "{{udid}}" {{PHONE_ENTITLEMENTS}} {{PHONE_BUNDLE_ID}}.watchkitapp

# signing-profile.sh picks the profile that holds the iPhone, the bundle identifier's or the team's
# wildcard one, and fails before building when neither does. The device build changes the
# configuration; analysing the ordinary one again afterwards keeps the next build from refusing to
# discard the analysis cache. The .ipa is copied out before any wait for an unlock, so restoring
# first is safe.
# The watch app's profile is picked apart from the iPhone app's, since Xcode can sign the two
# with different ones: an iPhone app with a capability takes its own, a watch app without the
# team's wildcard.
[doc('Install and launch a debug build, with its debug drawer, on the connected iPhone or the one with this UDID, waiting up to PHONE_UNLOCK_WAIT seconds (1800) for it to be unlocked; a newer install ends the wait')]
phone-install udid="":
    #!/usr/bin/env bash
    set -euo pipefail
    udid="{{udid}}"
    [[ -n "$udid" ]] || udid=$(bash {{PROJECT_ROOT}}/tools/iphone/connected-iphone.sh)
    profile=$(bash {{PROJECT_ROOT}}/tools/iphone/signing-profile.sh {{PHONE_BUNDLE_ID}} "$udid" {{PHONE_ENTITLEMENTS}})
    device=(--config=device --define=signing_profile="$profile")
    watch_profile=$(bash {{PROJECT_ROOT}}/tools/iphone/signing-profile.sh {{PHONE_BUNDLE_ID}}.watchkitapp "$udid")
    device+=(--define=watch_signing_profile="$watch_profile")
    # The Axiom token from the Keychain, when `just axiom-token` stored one; none sends nothing.
    while IFS= read -r flag; do device+=("$flag"); done < <(bash {{PROJECT_ROOT}}/tools/iphone/axiom-flags.sh)
    restore() { {{BAZEL}} build --nobuild --allow_analysis_cache_discard //Apps/MigraineTracker >/dev/null 2>&1 || true; }
    trap restore EXIT
    {{BAZEL}} build "${device[@]}" //Apps/MigraineTracker
    ipa="$({{BAZEL}} info "${device[@]}" execution_root 2>/dev/null)/$({{BAZEL}} cquery "${device[@]}" --output=files //Apps/MigraineTracker 2>/dev/null)"
    restore
    trap - EXIT
    bash {{PROJECT_ROOT}}/tools/iphone/install-iphone-app.sh "$ipa" "$udid"

# The release build carries dSYMs (--apple_generate_dsym, which also compiles full debug info), so
# Sentry can symbolicate its crash reports. They are among the app's outputs beside the .ipa, and
# are copied to RELEASE_DSYMS before the configuration is restored, where `just sentry-upload-dsyms`
# finds them.
[doc('Install and launch the optimized build, without the debug drawer, on the connected iPhone or the one with this UDID, waiting for it to be unlocked; its dSYMs go to .build/dsyms for `just sentry-upload-dsyms`')]
phone-install-release udid="":
    #!/usr/bin/env bash
    set -euo pipefail
    udid="{{udid}}"
    [[ -n "$udid" ]] || udid=$(bash {{PROJECT_ROOT}}/tools/iphone/connected-iphone.sh)
    profile=$(bash {{PROJECT_ROOT}}/tools/iphone/signing-profile.sh {{PHONE_BUNDLE_ID}} "$udid" {{PHONE_ENTITLEMENTS}})
    device=(--config=device --define=signing_profile="$profile" --apple_generate_dsym)
    watch_profile=$(bash {{PROJECT_ROOT}}/tools/iphone/signing-profile.sh {{PHONE_BUNDLE_ID}}.watchkitapp "$udid")
    device+=(--define=watch_signing_profile="$watch_profile")
    # The Axiom token from the Keychain, when `just axiom-token` stored one; none sends nothing.
    while IFS= read -r flag; do device+=("$flag"); done < <(bash {{PROJECT_ROOT}}/tools/iphone/axiom-flags.sh)
    restore() { {{BAZEL_RELEASE}} build --config=release --nobuild --allow_analysis_cache_discard //Apps/MigraineTracker >/dev/null 2>&1 || true; }
    trap restore EXIT
    {{BAZEL_RELEASE}} build --config=release "${device[@]}" //Apps/MigraineTracker
    root="$({{BAZEL_RELEASE}} info --config=release "${device[@]}" execution_root 2>/dev/null)"
    outputs="$({{BAZEL_RELEASE}} cquery --config=release "${device[@]}" --output=files //Apps/MigraineTracker 2>/dev/null)"
    ipa="$root/$(grep '\.ipa$' <<<"$outputs")"
    rm -rf "{{RELEASE_DSYMS}}"
    mkdir -p "{{RELEASE_DSYMS}}"
    # cquery lists the files inside each bundle's .dSYM, not the bundle itself.
    { grep -o '^.*\.dSYM' <<<"$outputs" || true; } | sort -u | while read -r dsym; do cp -R "$root/$dsym" "{{RELEASE_DSYMS}}/"; done
    restore
    trap - EXIT
    bash {{PROJECT_ROOT}}/tools/iphone/install-iphone-app.sh "$ipa" "$udid"

# Where `just phone-install-release` leaves the release build's dSYMs.
RELEASE_DSYMS := PROJECT_ROOT / ".build/dsyms"

# The Sentry project crash reports go to (Apps/MigraineTracker's DSN names it).
SENTRY_PROJECT := "mergeward/headfront"

# The CLI is `sentry` (the newer one, in ~/.local/bin) or else `sentry-cli`. The token is
# HEADFRONT_SENTRY_AUTH_TOKEN in the environment (the deploy workflow's secret), else the Keychain's
# headfront-sentry-auth-token, else the CLI's own login; with neither, or no dSYMs, it
# says so and skips, so it never fails a release for want of a credential.
[doc("Upload the dSYMs `just phone-install-release` left in .build/dsyms to Sentry, so its crash reports are symbolicated; skips with a line when there's no token or login")]
sentry-upload-dsyms:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! compgen -G "{{RELEASE_DSYMS}}/*.dSYM" >/dev/null; then
        echo "No dSYMs in {{RELEASE_DSYMS}}: run just phone-install-release first. Skipping the upload."
        exit 0
    fi
    if [[ -x "$HOME/.local/bin/sentry" ]]; then
        cli=("$HOME/.local/bin/sentry")
    elif command -v sentry >/dev/null; then
        cli=(sentry)
    elif command -v sentry-cli >/dev/null; then
        cli=(sentry-cli)
    else
        echo "Neither sentry nor sentry-cli is installed. Skipping the dSYM upload."
        exit 0
    fi
    if [[ -n "${HEADFRONT_SENTRY_AUTH_TOKEN:-}" ]]; then
        export SENTRY_AUTH_TOKEN="$HEADFRONT_SENTRY_AUTH_TOKEN" SENTRY_FORCE_ENV_TOKEN=1
    elif token=$(security find-generic-password -w -s headfront-sentry-auth-token 2>/dev/null) && [[ -n "$token" ]]; then
        export SENTRY_AUTH_TOKEN="$token" SENTRY_FORCE_ENV_TOKEN=1
    elif ! "${cli[@]}" auth status >/dev/null 2>&1 && ! "${cli[@]}" info >/dev/null 2>&1; then
        echo "No Sentry token in the environment (HEADFRONT_SENTRY_AUTH_TOKEN) or the Keychain (headfront-sentry-auth-token) and no CLI login. Skipping the dSYM upload."
        exit 0
    fi
    if [[ "${cli[0]}" == *sentry-cli ]]; then
        IFS=/ read -r org project <<<"{{SENTRY_PROJECT}}"
        "${cli[@]}" debug-files upload --org "$org" --project "$project" "{{RELEASE_DSYMS}}"
    else
        "${cli[@]}" debug-file upload "{{SENTRY_PROJECT}}" "{{RELEASE_DSYMS}}" --type dsym
    fi

# Where `just testflight` leaves each upload's .ipa, named by its build number.
TESTFLIGHT_IPAS := PROJECT_ROOT / ".build/testflight"

# One command after the one-time setup (`just asc-key`, `just beta-contact`, and the app's record in
# App Store Connect). Every push to main runs it on GitHub Actions too (.github/workflows/deploy.yml),
# with each credential from the environment variable named by its Keychain service
# (tools/testflight/check-credentials.sh) and the certificate imported from a secret. fastlane (fastlane/Fastfile, through Bundler) makes or fetches the Apple
# Distribution certificate and the App Store profiles; Bazel builds the app optimized and signs the
# app, the watch app and the widget with them (--define=signing_profile=appstore), its version from
# Apps/MigraineTracker's apple_bundle_version and its build number from
# tools/testflight/build-number.sh, given as --embed_label; fastlane uploads it, puts it in the
# external group Testers with its public link, and submits it for Beta App Review. Then the dSYMs go
# to Sentry when a token or login allows, and a local tag, testflight/<build>, marks what went, which
# the next upload's changelog starts from (push it yourself). Before building it checks that the
# CloudKit Production schema holds every record type, field and index Development holds
# (tools/testflight/check-cloudkit-schema.py, with the token just cloudkit-token stores), and stops
# when it doesn't. The release configuration is analysed
# again afterwards, as phone-install-release does.
[doc('Build, sign and upload the app to TestFlight, distribute it to the external group Testers and submit it for Beta App Review; needs just asc-key and just beta-contact once')]
testflight:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{PROJECT_ROOT}}
    bash tools/testflight/check-credentials.sh
    # The gems' native extensions build with Xcode's clang (/usr/bin), not a toolchain's that may come
    # first on PATH (swiftly's fails to find its snapshot), and with this Ruby's own bundle.
    bundle check >/dev/null 2>&1 || PATH="$(ruby -e 'print RbConfig::CONFIG["bindir"]'):/usr/bin:$PATH" bundle install
    bundle exec fastlane certificates
    # Production's CloudKit schema must hold what Development's does, or every tester's sync fails;
    # skipped with a line when there's no management token (just cloudkit-token).
    python3 tools/testflight/check-cloudkit-schema.py
    build=$(bash tools/testflight/build-number.sh .)
    release=(--config=release --config=device --define=signing_profile=appstore --define=apple.add_debugger_entitlement=no --apple_generate_dsym --embed_label="headfront_build_$build")
    # The Axiom token from the Keychain, when `just axiom-token` stored one; none sends nothing.
    while IFS= read -r flag; do release+=("$flag"); done < <(bash tools/iphone/axiom-flags.sh)
    restore() { {{BAZEL_RELEASE}} build --config=release --nobuild --allow_analysis_cache_discard //Apps/MigraineTracker >/dev/null 2>&1 || true; }
    # With the output base shared on CI, nothing builds after this, so there is no analysis to restore.
    [[ "${HEADFRONT_SHARED_OUTPUT_BASE:-}" == 1 ]] || trap restore EXIT
    {{BAZEL_RELEASE}} build "${release[@]}" //Apps/MigraineTracker
    root="$({{BAZEL_RELEASE}} info "${release[@]}" execution_root 2>/dev/null)"
    outputs="$({{BAZEL_RELEASE}} cquery "${release[@]}" --output=files //Apps/MigraineTracker 2>/dev/null)"
    mkdir -p "{{TESTFLIGHT_IPAS}}"
    ipa="{{TESTFLIGHT_IPAS}}/Headfront-$build.ipa"
    cp "$root/$(grep '\.ipa$' <<<"$outputs")" "$ipa"
    chmod u+w "$ipa"
    rm -rf "{{RELEASE_DSYMS}}"
    mkdir -p "{{RELEASE_DSYMS}}"
    # cquery lists the files inside each bundle's .dSYM, not the bundle itself.
    { grep -o '^.*\.dSYM' <<<"$outputs" || true; } | sort -u | while read -r dsym; do cp -R "$root/$dsym" "{{RELEASE_DSYMS}}/"; done
    restore
    trap - EXIT
    # What to Test, kept beside the .ipa, where CI's job summary reads it after the tag is made.
    changelog="{{TESTFLIGHT_IPAS}}/Headfront-$build.txt"
    bash tools/testflight/changelog.sh . >"$changelog"
    bundle exec fastlane beta ipa:"$ipa" build:"$build" changelog:"$changelog"
    # The dSYMs are best effort: Sentry sometimes holds an upload open while it assembles the files, and a
    # build already in TestFlight shouldn't wait on it, so it gets 10 minutes and a warning past them.
    perl -e '$pid = fork // die; if (!$pid) { setpgrp; exec @ARGV } $SIG{ALRM} = sub { kill "TERM", -$pid }; alarm 600; waitpid $pid, 0; exit($? ? 1 : 0)' {{just_executable()}} --justfile {{justfile()}} sentry-upload-dsyms || echo "warning: the dSYM upload to Sentry failed or ran past 10 minutes; run just sentry-upload-dsyms to try again."
    git tag -a -m "TestFlight build $build" "testflight/$build"
    echo "Build $build is in TestFlight, submitted for Beta App Review. Tagged testflight/$build here: git push origin testflight/$build"

# The App Store listing lives in fastlane/: metadata/ (the text, categories and copyright),
# screenshots/ (`just app-store-screenshots`), age_rating.json and app_privacy_details.json.
# tools/testflight/check-listing.py checks it against App Store Connect's limits, uploading nothing.
[doc('Check the App Store listing in fastlane/ (required fields, length limits, categories, screenshot sizes) without uploading anything')]
app-store-check:
    python3 {{PROJECT_ROOT}}/tools/testflight/check-listing.py {{PROJECT_ROOT}}/fastlane

# Checks the credentials and the listing first (tools/testflight/app-store-metadata.sh), then fastlane
# deliver uploads the text, the age rating, the review contact and the screenshots to the App Store
# version named by the app's version. It uploads no build and never submits the app for review; the
# icon comes from the build attached to the version.
[doc('Upload the App Store listing (text, age rating, screenshots) from fastlane/ to App Store Connect, without a build or a submission for review; needs just asc-key and just beta-contact once')]
app-store-metadata:
    bash {{PROJECT_ROOT}}/tools/testflight/app-store-metadata.sh {{PROJECT_ROOT}}

# App Store Connect takes App Privacy answers only from a signed-in Apple ID, so fastlane asks for the
# password and a two-factor code: the Apple ID is FASTLANE_USER, HEADFRONT_APPLE_ID or the Keychain's
# headfront-apple-id.
[doc('Upload and publish the App Privacy answers in fastlane/app_privacy_details.json, signing in with an Apple ID')]
app-store-privacy:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{PROJECT_ROOT}}
    python3 tools/testflight/check-listing.py fastlane
    bundle check >/dev/null 2>&1 || PATH="$(ruby -e 'print RbConfig::CONFIG["bindir"]'):/usr/bin:$PATH" bundle install
    bundle exec fastlane app_privacy

# Each value is read with the input hidden and handed to security's own command reader, so none
# appears in a process's arguments. The .p8 is kept base64-encoded, on one line, which fastlane
# decodes (fastlane/Fastfile); the file itself can go once it's stored.
[doc('Store the App Store Connect API key just testflight signs and uploads with in the login Keychain (asks for its key ID, issuer ID and .p8 file)')]
asc-key:
    #!/usr/bin/env bash
    set -euo pipefail
    read -r -s -p "App Store Connect API key ID (hidden): " key_id
    echo
    read -r -s -p "Issuer ID (hidden): " issuer_id
    echo
    read -r -p "Path to the key's .p8 file (AuthKey_<key ID>.p8): " p8
    p8="${p8/#\~/$HOME}"
    if [[ -z "$key_id" || -z "$issuer_id" || ! -f "$p8" ]]; then
        echo "Needs the key ID, the issuer ID and a .p8 file that exists; nothing stored" >&2
        exit 1
    fi
    key=$(base64 -i "$p8" | tr -d '\n')
    printf 'add-generic-password -U -a %s -s %s -w %s\n' \
        "$USER" headfront-asc-key-id "$key_id" \
        "$USER" headfront-asc-issuer-id "$issuer_id" \
        "$USER" headfront-asc-key-p8 "$key" | security -i >/dev/null
    echo "Stored. just testflight reads it from the Keychain; the .p8 file isn't needed here any more."

# Not secrets, so asked for in the open; HEADFRONT_BETA_CONTACT_FIRST_NAME, _LAST_NAME, _EMAIL and
# _PHONE in the environment stand in for any of them.
[doc("Store the contact Beta App Review calls about a TestFlight build in the login Keychain (asks for a first and last name, an email and a phone number); the email is also the testers' feedback address")]
beta-contact:
    #!/usr/bin/env bash
    set -euo pipefail
    for field in first-name last-name email phone; do
        read -r -p "Beta App Review contact, ${field/-/ }: " value
        if [[ -z "$value" ]]; then
            echo "No ${field/-/ } entered; stopped" >&2
            exit 1
        fi
        security add-generic-password -U -a "$USER" -s "headfront-beta-contact-$field" -w "$value"
    done
    echo "Stored. just testflight gives it to Beta App Review with each build."

# The repository the deploy workflow (.github/workflows/deploy.yml) runs in.
GITHUB_REPOSITORY := "Tyler-Keith-Thompson/MigraineTracker"

# Each secret is the environment variable the scripts read in place of a Keychain item, named by its
# service in capitals with underscores, so the workflow passes it under the same name. Every value
# goes from the Keychain into a shell variable and through a pipe into gh's standard input, never a
# process's arguments or the terminal. The Apple Distribution certificate is exported from the login
# Keychain, where fastlane's cert put its private key: every identity goes to a scratch p12 (macOS
# can't export one alone), LibreSSL's openssl (/usr/bin, which reads and writes the algorithms
# security does) picks the newest Apple Distribution certificate and the key whose public key
# matches it, and writes them to a p12 of their own under a new random password, kept in the
# Keychain as headfront-dist-cert-password. The scratch files are in a directory only this user can
# read, deleted on exit. macOS may ask once to allow the export of each private key.
[doc('Set every secret the deploy workflow needs on GitHub from the Keychain (gh secret set), the Apple Distribution certificate exported as a p12; prints the names set and any missing')]
ci-secrets:
    #!/usr/bin/env bash
    set -euo pipefail
    repository="{{GITHUB_REPOSITORY}}"
    account=${USER:-$(id -un)}
    set_names=()
    missing=()
    required_missing=0
    # put reads the value on standard input and runs in this shell (a process substitution feeds it,
    # not a pipe), so the names it records stay.
    put() { # name
        gh secret set "$1" --repo "$repository" >/dev/null
        set_names+=("$1")
    }
    from_keychain() { # secret name, service, account, required or optional
        local value
        if value=$(security find-generic-password -w -s "$2" -a "$3" 2>/dev/null) && [[ -n "$value" ]]; then
            put "$1" < <(printf '%s' "$value")
        else
            missing+=("$1 (Keychain: $2; $4)")
            [[ "$4" == optional ]] || required_missing=1
        fi
    }
    for service in headfront-asc-key-id headfront-asc-issuer-id headfront-asc-key-p8 \
        headfront-beta-contact-first-name headfront-beta-contact-last-name \
        headfront-beta-contact-email headfront-beta-contact-phone; do
        from_keychain "$(tr 'a-z-' 'A-Z_' <<<"$service")" "$service" "$account" required
    done
    # Without these the app sends no logs, the dSYMs aren't uploaded, the CloudKit Production schema
    # isn't checked and Bazel builds from scratch.
    for service in headfront-axiom-ingest-token headfront-sentry-auth-token headfront-cloudkit-management-token; do
        from_keychain "$(tr 'a-z-' 'A-Z_' <<<"$service")" "$service" "$account" optional
    done
    from_keychain BUILDBUDDY_API_KEY buildbuddy api-key optional

    scratch=$(mktemp -d)
    chmod 700 "$scratch"
    trap 'rm -rf "$scratch"' EXIT
    export_password=$(/usr/bin/openssl rand -hex 24)
    # fastlane's cert keeps each certificate it makes (<id>.cer, DER) and its private key (<id>.p12, which
    # holds a PEM key) in the signing directory the Fastfile names: read there first, as exporting the
    # login Keychain's identities asks macOS for permission in a dialog, which needs someone at the Mac.
    certificate=""
    key=""
    signing="$HOME/Library/Application Support/Headfront/signing"
    newest=0
    for candidate in "$signing"/*.cer; do
        [[ -f "$candidate" && -f "${candidate%.cer}.p12" ]] || continue
        pem="$scratch/$(basename "${candidate%.cer}").pem"
        /usr/bin/openssl x509 -inform DER -in "$candidate" -out "$pem" 2>/dev/null || continue
        /usr/bin/openssl x509 -in "$pem" -noout -subject 2>/dev/null | grep -q "Apple Distribution" || continue
        [[ "$(/usr/bin/openssl pkey -in "${candidate%.cer}.p12" -pubout 2>/dev/null)" == "$(/usr/bin/openssl x509 -in "$pem" -noout -pubkey)" ]] || continue
        expiry=$(date -j -f "%b %e %T %Y %Z" "$(/usr/bin/openssl x509 -in "$pem" -noout -enddate | cut -d= -f2)" +%s 2>/dev/null || echo 1)
        if (( expiry > newest )); then newest=$expiry; certificate=$pem; key=${candidate%.cer}.p12; fi
    done
    if [[ -n "$key" ]] || { security export -k login.keychain-db -t identities -f pkcs12 -P "$export_password" -o "$scratch/all.p12" >/dev/null 2>&1 \
        && EXPORT_PASSWORD="$export_password" /usr/bin/openssl pkcs12 -in "$scratch/all.p12" -passin env:EXPORT_PASSWORD -nodes -out "$scratch/all.pem" 2>/dev/null; }; then
      if [[ -z "$key" ]]; then
        # One file a PEM block: cert-N.pem and key-N.pem.
        awk -v dir="$scratch" '
            /-----BEGIN CERTIFICATE-----/ { n++; out = dir "/cert-" n ".pem" }
            /-----BEGIN (RSA |EC )?PRIVATE KEY-----/ { n++; out = dir "/key-" n ".pem" }
            out { print > out }
            /-----END / { close(out); out = "" }
        ' "$scratch/all.pem"
        certificate=""
        newest=0
        for candidate in "$scratch"/cert-*.pem; do
            [[ -f "$candidate" ]] || continue
            /usr/bin/openssl x509 -in "$candidate" -noout -subject 2>/dev/null | grep -q "Apple Distribution" || continue
            expiry=$(date -j -f "%b %e %T %Y %Z" "$(/usr/bin/openssl x509 -in "$candidate" -noout -enddate | cut -d= -f2)" +%s 2>/dev/null || echo 1)
            if (( expiry > newest )); then newest=$expiry; certificate=$candidate; fi
        done
        key=""
        if [[ -n "$certificate" ]]; then
            public=$(/usr/bin/openssl x509 -in "$certificate" -noout -pubkey)
            for candidate in "$scratch"/key-*.pem; do
                [[ -f "$candidate" ]] || continue
                if [[ "$(/usr/bin/openssl pkey -in "$candidate" -pubout 2>/dev/null)" == "$public" ]]; then key=$candidate; break; fi
            done
        fi
      fi
        if [[ -n "$certificate" && -n "$key" ]]; then
            password=$(/usr/bin/openssl rand -hex 24)
            DIST_CERT_PASSWORD="$password" /usr/bin/openssl pkcs12 -export -in "$certificate" -inkey "$key" \
                -name "Apple Distribution" -passout env:DIST_CERT_PASSWORD -out "$scratch/distribution.p12"
            printf 'add-generic-password -U -a %s -s %s -w %s\n' "$account" headfront-dist-cert-password "$password" | security -i >/dev/null
            put DIST_CERT_P12 < <(base64 -i "$scratch/distribution.p12" | tr -d '\n')
            put DIST_CERT_PASSWORD < <(printf '%s' "$password")
        else
            missing+=("DIST_CERT_P12 and DIST_CERT_PASSWORD (no Apple Distribution certificate with its private key in the login Keychain: run just testflight once; required)")
            required_missing=1
        fi
    else
        missing+=("DIST_CERT_P12 and DIST_CERT_PASSWORD (the login Keychain's identities couldn't be exported; required)")
        required_missing=1
    fi

    for name in ${set_names[@]+"${set_names[@]}"}; do echo "Set $name"; done
    for name in ${missing[@]+"${missing[@]}"}; do echo "Missing $name"; done
    (( required_missing == 0 ))

[doc('Run one test target, e.g. just test-one //Tests/<Module>Tests')]
test-one target:
    {{BAZEL}} test {{target}}

[doc('Run tests matching a filter, e.g. just filter HomeView')]
filter pattern:
    {{BAZEL}} test //... --test_filter={{pattern}}

# The live tests are `manual` (LIVE_TEST_TAGS), so `//...` never reaches them: they are named here.
[doc('Run the live tests (LIVE_TESTS in scripts/modules.py) against their real services, with their credentials exported (TEST_ENVIRONMENT); `just test` never runs them')]
live-test *args:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{PROJECT_ROOT}}
    targets=$(python3 -c 'import sys; sys.path.insert(0, "scripts"); import modules; print(" ".join("//Tests/" + name for name in modules.LIVE_TESTS))')
    if [[ -z "$targets" ]]; then
        echo "No live tests: LIVE_TESTS in scripts/modules.py is empty"
        exit 0
    fi
    {{BAZEL}} test $targets --test_output=all {{args}}

[doc('Run the speed-reliant tests (the PerformanceTests targets) optimized (-O); the rest run in debug only')]
test-release:
    {{BAZEL_RELEASE}} test --config=release //...

[doc('Re-resolve SwiftPM dependencies for Bazel after editing PACKAGES in scripts/modules.py')]
resolve:
    cd {{PROJECT_ROOT}}/swift && {{SWIFT}} package resolve

[doc('Regenerate every BUILD.bazel, the umbrella module and swift/Package.swift from scripts/modules.py')]
modules:
    python3 {{PROJECT_ROOT}}/scripts/modules.py

[doc('Refresh the checked-in copies of generated sources (GENERATED_SOURCES in scripts/modules.py), which each <Name>_test checks')]
sources:
    #!/usr/bin/env bash
    set -euo pipefail
    cd {{PROJECT_ROOT}}
    targets=$({{BAZEL}} query 'attr(generator_function, generated_swift_source, kind(genrule, //Sources/... + //Tests/...))')
    [ -n "$targets" ] || { echo "No generated sources (GENERATED_SOURCES in scripts/modules.py)."; exit 0; }
    # An Apple-only generator (APPLE_ONLY_GENERATED_SOURCES) is incompatible off a Mac: skip it there.
    {{BAZEL}} build --skip_incompatible_explicit_targets $targets
    for target in $targets; do
        package="${target#//}"; package="${package%%:*}"
        for output in $({{BAZEL}} cquery "$target" --output=files 2>/dev/null); do
            [ -f "$output" ] || continue
            copy="$package/Generated/${output#*/bin/$package/}"
            mkdir -p "$(dirname "$copy")"
            install -m 644 "$output" "$copy"
        done
    done

[doc('Build the combined DocC site for every library module into .build/docs')]
docs:
    {{BAZEL}} build //:docs
    rm -rf {{PROJECT_ROOT}}/.build/docs && mkdir -p {{PROJECT_ROOT}}/.build
    cp -RL {{PROJECT_ROOT}}/bazel-bin/docs {{PROJECT_ROOT}}/.build/docs && chmod -R u+w {{PROJECT_ROOT}}/.build/docs

[doc('Mutation testing: plant the bugs in scripts/mutants/<Module>.py and check the tests catch each, e.g. just mutate <Module>, or just mutate <Module> --all')]
mutate module *args="":
    python3 {{PROJECT_ROOT}}/scripts/mutate.py {{module}} {{args}}

[doc('Generate an Xcode project from the Bazel graph and open it')]
generate *args="":
    @bash scripts/generate-xcodeproj.sh {{args}}

[doc('Build optimized: the library and the speed-reliant tests, not the debug-only test targets')]
release:
    {{BAZEL_RELEASE}} build --config=release //...

# `-w` last, with no value, has security ask for the token itself without echoing it, so it never
# appears in a process's arguments; the phone recipes read it back (tools/iphone/axiom-flags.sh).
[doc('Store the Axiom API token remote logging sends with in the login Keychain (asks for it): the phone install recipes then build it into the app; without it the app sends nothing')]
axiom-token:
    security add-generic-password -U -a "$USER" -s headfront-axiom-ingest-token -w
    @echo "Stored. The next just phone-install or phone-install-release builds it in."

# The same way: `-w` last has security ask for the token. just testflight's schema check reads it back
# (tools/testflight/check-cloudkit-schema.py) and just ci-secrets uploads it.
[doc('Store the CloudKit management token (CloudKit Console, the container, Tokens & Keys) in the login Keychain (asks for it): just testflight then checks the Production schema before uploading')]
cloudkit-token:
    security add-generic-password -U -a "$USER" -s headfront-cloudkit-management-token -w
    @echo "Stored. just testflight checks the CloudKit Production schema with it; just ci-secrets gives it to the deploy workflow."

[doc('Store the BuildBuddy API key in the login Keychain (asks for it), once per Mac: every project from the template then builds with the remote cache (tools/bazel)')]
buildbuddy-key:
    #!/usr/bin/env bash
    set -euo pipefail
    read -r -s -p "BuildBuddy API key (hidden): " key
    echo
    if [ -z "$key" ]; then
        echo "No key entered; nothing stored" >&2
        exit 1
    fi
    # Through security's own command reader, so the key never appears in a process's arguments.
    printf 'add-generic-password -U -s buildbuddy -a api-key -l "BuildBuddy API key" -w %s\n' "$key" | security -i >/dev/null
    echo "Stored. Builds use BuildBuddy from the next Bazel command."

# The checkout of ProjectTemplate this project came from; .template.json records the commit.
PROJECT_TEMPLATE := env("PROJECT_TEMPLATE", home_directory() / "workspace" / "ProjectTemplate")

[doc('Merge the project template’s changes since .template.json’s commit into this checkout (needs a clean worktree), e.g. just template-update, or just template-update --to <commit>')]
template-update *args="":
    python3 {{PROJECT_TEMPLATE}}/template.py update {{PROJECT_ROOT}} {{args}}

[doc('Remove all build artifacts')]
clean:
    {{BAZEL}} clean
    {{BAZEL_RELEASE}} clean || true
    rm -rf {{PROJECT_ROOT}}/.build

[doc('Print the dependency graph of a target')]
deps target="//Sources/MigraineTracker":
    {{BAZEL}} query 'deps({{target}})' --output=label_kind

[doc('List every buildable target')]
targets:
    {{BAZEL}} query '//...' --output=label_kind
