"""Tests of the iPhone scripts (`just phone-install`, `just phone-provision`) against stand-ins.

A stand-in `xcrun` on PATH answers `devicectl list devices` with a device list the test writes, and
every other devicectl call with the next line of a plan: `ok` succeeds, anything else is printed as
devicectl's failure. Stand-in `xcodebuild` and `security` do the same for provisioning. No iPhone,
Xcode or real devicectl is involved.
"""

import json
import os
import pathlib
import plistlib
import stat
import subprocess
import tempfile
import time
import unittest
import zipfile

HERE = pathlib.Path("tools/iphone").resolve()
INSTALL = HERE / "install-iphone-app.sh"
CONNECTED = HERE / "connected-iphone.sh"
PROVISION = HERE / "provision-iphone.sh"
SIGNING_PROFILE = HERE / "signing-profile.sh"
AXIOM_FLAGS = HERE / "axiom-flags.sh"

STILL_LOCKED = "ERROR: The operation failed because the device was still locked. (com.apple.dt.CoreDeviceError error 10003 (0x2713))"
DISK_IMAGE = "ERROR: Failed to read the metadata for the developer disk image mounted on this device. (com.apple.dt.CoreDeviceError error 12018 (0x2EF2))"

STAND_IN_XCRUN = """#!/usr/bin/env bash
echo "$*" >>"{work}/calls"
if [[ "$1 $2 $3" == "devicectl list devices" ]]; then
    cp "{work}/devices.json" "$5"
    exit 0
fi
line=$(head -1 "{work}/plan")
tail -n +2 "{work}/plan" >"{work}/plan.rest" && mv "{work}/plan.rest" "{work}/plan"
[[ "$line" == ok ]] && exit 0
echo "$line"
exit 1
"""

# xcodebuild prints what the test gives it, and copies the profile the test gives it where Xcode
# keeps them, as automatic signing would.
STAND_IN_XCODEBUILD = """#!/usr/bin/env bash
echo "$*" >>"{work}/xcodebuild-calls"
cat "{work}/xcodebuild-output" 2>/dev/null
for made in "{work}"/*.mobileprovision; do
    [[ -f "$made" ]] || continue
    mkdir -p "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
    cp "$made" "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/"
done
exit 65
"""

# The profiles the tests write are plain plists, so decoding one is reading it. The Keychain holds
# no certificate, and a generic password only when the test writes one: the Axiom token, for the
# account the test names, as security prints a password asked for with -w.
STAND_IN_SECURITY = """#!/usr/bin/env bash
if [[ "$1" == cms ]]; then cat "$4"; exit 0; fi
if [[ "$*" == "find-generic-password -w -s headfront-axiom-ingest-token -a $(cat "{work}/keychain-account" 2>/dev/null)" && -f "{work}/keychain-token" ]]; then
    cat "{work}/keychain-token"
    exit 0
fi
echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >&2
exit 44
"""


def device(udid, reality="physical", device_type="iPhone", tunnel="connected", developer_mode="enabled"):
    hardware = {"udid": udid, "deviceType": device_type}
    if reality is not None:
        hardware["reality"] = reality
    return {
        "hardwareProperties": hardware,
        "connectionProperties": {"tunnelState": tunnel},
        "deviceProperties": {"developerModeStatus": developer_mode} if developer_mode else {},
    }


class StandIns:
    """A directory of stand-in tools, a plan for devicectl and a device list."""

    def __init__(self, test, plan=(), devices=(), tmp=None):
        self.work = pathlib.Path(tempfile.mkdtemp())
        test.addCleanup(subprocess.run, ["rm", "-rf", str(self.work)])
        self.tmp = tmp or self.work / "tmp"
        self.tmp.mkdir(exist_ok=True)
        self.home = self.work / "home"
        self.home.mkdir()
        bin_dir = self.work / "bin"
        bin_dir.mkdir()
        for name, body in [("xcrun", STAND_IN_XCRUN), ("xcodebuild", STAND_IN_XCODEBUILD), ("security", STAND_IN_SECURITY)]:
            path = bin_dir / name
            path.write_text(body.format(work=self.work))
            path.chmod(path.stat().st_mode | stat.S_IXUSR)
        (self.work / "plan").write_text("".join(line + "\n" for line in plan))
        (self.work / "devices.json").write_text(json.dumps({"result": {"devices": list(devices)}}))
        self.path = f"{bin_dir}:{os.environ.get('PATH', '/usr/bin:/bin')}"

    def ipa(self, identifier="com.example.app"):
        ipa = self.work / "App.ipa"
        with zipfile.ZipFile(ipa, "w") as archive:
            archive.writestr("Payload/App.app/Info.plist", plistlib.dumps({"CFBundleIdentifier": identifier}))
        return ipa

    def environment(self, poll=0, wait=60, **extra):
        return {
            "PATH": self.path,
            "HOME": str(self.home),
            "TMPDIR": str(self.tmp),
            "PHONE_UNLOCK_POLL": str(poll),
            "PHONE_UNLOCK_WAIT": str(wait),
            **extra,
        }

    def calls(self, name="calls"):
        path = self.work / name
        return path.read_text().splitlines() if path.exists() else []


def run(arguments, environment):
    return subprocess.run(["bash", *map(str, arguments)], env=environment, capture_output=True, text=True, timeout=60)


class AxiomFlagsTests(unittest.TestCase):
    def test_a_token_in_the_keychain_becomes_a_define_with_the_event_service_and_cache_uploads_off(self):
        stand_ins = StandIns(self)
        (stand_ins.work / "keychain-account").write_text("tester")
        (stand_ins.work / "keychain-token").write_text("xaat-stand-in\n")
        expected = ["--define=axiom_ingest_token=xaat-stand-in", "--bes_backend=", "--remote_upload_local_results=false"]

        actual = run([AXIOM_FLAGS], stand_ins.environment(USER="tester"))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout.splitlines(), expected)
        self.assertEqual(actual.stderr, "")

    def test_a_token_in_the_environment_comes_before_the_keychain(self):
        stand_ins = StandIns(self)
        (stand_ins.work / "keychain-account").write_text("tester")
        (stand_ins.work / "keychain-token").write_text("xaat-keychain\n")
        expected = ["--define=axiom_ingest_token=xaat-environment", "--bes_backend=", "--remote_upload_local_results=false"]

        actual = run([AXIOM_FLAGS], stand_ins.environment(USER="tester", HEADFRONT_AXIOM_INGEST_TOKEN="xaat-environment"))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout.splitlines(), expected)
        self.assertEqual(actual.stderr, "")

    def test_an_empty_variable_falls_back_to_the_keychain(self):
        stand_ins = StandIns(self)
        (stand_ins.work / "keychain-account").write_text("tester")
        (stand_ins.work / "keychain-token").write_text("xaat-keychain\n")
        expected = ["--define=axiom_ingest_token=xaat-keychain", "--bes_backend=", "--remote_upload_local_results=false"]

        actual = run([AXIOM_FLAGS], stand_ins.environment(USER="tester", HEADFRONT_AXIOM_INGEST_TOKEN=""))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout.splitlines(), expected)

    def test_no_token_in_the_keychain_prints_nothing_and_succeeds(self):
        stand_ins = StandIns(self)
        (stand_ins.work / "keychain-account").write_text("tester")

        actual = run([AXIOM_FLAGS], stand_ins.environment(USER="tester"))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "")
        self.assertEqual(actual.stderr, "")

    def test_another_accounts_token_isnt_read(self):
        stand_ins = StandIns(self)
        (stand_ins.work / "keychain-account").write_text("someone-else")
        (stand_ins.work / "keychain-token").write_text("xaat-stand-in\n")

        actual = run([AXIOM_FLAGS], stand_ins.environment(USER="tester"))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "")

    def test_an_empty_token_prints_nothing(self):
        stand_ins = StandIns(self)
        (stand_ins.work / "keychain-account").write_text("tester")
        (stand_ins.work / "keychain-token").write_text("")

        actual = run([AXIOM_FLAGS], stand_ins.environment(USER="tester"))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "")


class InstallTests(unittest.TestCase):
    def test_a_phone_still_locked_is_waited_for_until_the_install_succeeds(self):
        stand_ins = StandIns(self, plan=[STILL_LOCKED] * 4 + ["ok", "ok"])

        actual = run([INSTALL, stand_ins.ipa(), "TEST-UDID"], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(len(stand_ins.calls()), 6)
        self.assertEqual(actual.stderr.count("The iPhone is locked; waiting"), 1)
        self.assertIn("Launched.", actual.stderr)

    def test_the_capitalised_locked_is_waited_for(self):
        stand_ins = StandIns(self, plan=["ERROR: Locked (com.apple.dt.CoreDeviceError error 9999)"] * 4 + ["ok", "ok"])

        actual = run([INSTALL, stand_ins.ipa(), "TEST-UDID"], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)

    def test_core_device_error_10003_alone_counts_as_locked(self):
        error = "ERROR: something went wrong (com.apple.dt.CoreDeviceError error 10003 (0x2713))"
        stand_ins = StandIns(self, plan=[error] * 4 + ["ok", "ok"])

        actual = run([INSTALL, stand_ins.ipa(), "TEST-UDID"], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)

    def test_the_install_and_launch_name_the_app_and_bundle_identifier_in_the_ipa(self):
        stand_ins = StandIns(self, plan=["ok", "ok"])

        actual = run([INSTALL, stand_ins.ipa("com.example.greeter"), "TEST-UDID"], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)
        install, launch = stand_ins.calls()
        self.assertTrue(install.startswith("devicectl device install app --device TEST-UDID "), install)
        self.assertTrue(install.endswith("/Payload/App.app"), install)
        self.assertEqual(launch, "devicectl device process launch --device TEST-UDID com.example.greeter")

    def test_another_error_gives_up_after_three_tries(self):
        stand_ins = StandIns(self, plan=[DISK_IMAGE] * 3 + ["ok", "ok"])

        actual = run([INSTALL, stand_ins.ipa(), "TEST-UDID"], stand_ins.environment())

        self.assertEqual(actual.returncode, 1)
        self.assertEqual(len(stand_ins.calls()), 3)
        self.assertIn("can't be reached", actual.stderr)

    def test_a_phone_locked_past_the_wait_gives_up(self):
        stand_ins = StandIns(self, plan=[STILL_LOCKED] * 3)

        actual = run([INSTALL, stand_ins.ipa(), "TEST-UDID"], stand_ins.environment(poll=1, wait=1))

        self.assertEqual(actual.returncode, 2)
        self.assertIn("stayed locked for 1 seconds", actual.stderr)

    def test_no_connected_iphone_fails_before_installing(self):
        stand_ins = StandIns(self, plan=["ok", "ok"], devices=[device("SIM", reality="simulated")])

        actual = run([INSTALL, stand_ins.ipa()], stand_ins.environment())

        self.assertEqual(actual.returncode, 1)
        self.assertIn("No iPhone connected", actual.stderr)
        self.assertEqual(len(stand_ins.calls()), 1)

    def test_a_newer_install_ends_an_earlier_ones_wait(self):
        earlier = StandIns(self, plan=[STILL_LOCKED] * 200)
        newer = StandIns(self, plan=["ok", "ok"], tmp=earlier.tmp)
        waiting = subprocess.Popen(
            ["bash", str(INSTALL), str(earlier.ipa()), "TEST-UDID"],
            env=earlier.environment(poll=1, wait=600),
            stderr=subprocess.PIPE,
            text=True,
        )
        self.addCleanup(waiting.kill)
        # The gate: the earlier install records itself as waiting once it has said so.
        waiter = earlier.tmp / "phone-install-com.example.app-TEST-UDID.pid"
        deadline = time.monotonic() + 30
        while not waiter.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        self.assertTrue(waiter.exists(), "the earlier install never started waiting")

        actual = run([INSTALL, newer.ipa(), "TEST-UDID"], newer.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)
        _, earlier_output = waiting.communicate(timeout=30)
        self.assertEqual(waiting.returncode, 3)
        self.assertIn("A newer install replaced this one", earlier_output)
        self.assertFalse(waiter.exists())


class ConnectedIPhoneTests(unittest.TestCase):
    def test_a_phone_without_a_reality_key_is_found(self):
        devices = [device("SIM", reality="simulated"), device("NEW-PHONE", reality=None)]
        stand_ins = StandIns(self, devices=devices)

        actual = run([CONNECTED], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout.strip(), "NEW-PHONE")

    def test_simulators_unreachable_phones_and_other_devices_are_skipped(self):
        devices = [
            device("SIM", reality="simulated"),
            device("GONE", tunnel="unavailable"),
            device("IPAD", device_type="iPad"),
            device("PHONE"),
        ]
        stand_ins = StandIns(self, devices=devices)

        actual = run([CONNECTED], stand_ins.environment())

        self.assertEqual(actual.stdout.strip(), "PHONE")

    def test_no_iphone_fails_saying_so(self):
        stand_ins = StandIns(self, devices=[device("SIM", reality="simulated")])

        actual = run([CONNECTED], stand_ins.environment())

        self.assertEqual(actual.returncode, 1)
        self.assertEqual(actual.stdout, "")
        self.assertIn("No iPhone connected", actual.stderr)


def profile(identifier, devices, entitlements=None):
    return plistlib.dumps({
        "Name": f"iOS Team Provisioning Profile: {identifier}",
        "ProvisionedDevices": devices,
        "Entitlements": {"application-identifier": f"TEAM123.{identifier}", **(entitlements or {})},
    })


def entitlements_file(stand_ins, entitlements):
    path = stand_ins.work / "App.entitlements"
    path.write_bytes(plistlib.dumps(entitlements))
    return path


HEALTHKIT = {"com.apple.developer.healthkit": True}
# The app's iCloud entitlements, and what a development profile made for them grants: every service
# as "*", and the containers as a list.
ICLOUD = {
    "com.apple.developer.icloud-container-identifiers": ["iCloud.com.example.app"],
    "com.apple.developer.icloud-services": ["CloudKit"],
}
ICLOUD_GRANTED = {
    "com.apple.developer.icloud-container-identifiers": ["iCloud.com.example.app"],
    "com.apple.developer.icloud-services": "*",
}


class ProvisionTests(unittest.TestCase):
    def provision(self, stand_ins, *embedded, **environment):
        # The embedded apps' bundle identifiers follow the entitlements file, empty here.
        arguments = [PROVISION, "xcode/App.xcodeproj", "App", "com.example.app", "PHONE", *(["", *embedded] if embedded else [])]
        return run(arguments, stand_ins.environment(**environment))

    def test_a_profile_that_includes_the_phone_succeeds(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["OTHER", "PHONE"]))

        actual = self.provision(stand_ins, DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertIn("includes this iPhone (PHONE)", actual.stdout)
        (call,) = stand_ins.calls("xcodebuild-calls")
        self.assertIn("-destination id=PHONE", call)
        self.assertIn("DEVELOPMENT_TEAM=TEAM123", call)

    def test_the_teams_wildcard_profile_that_includes_the_phone_succeeds(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("*", ["PHONE"]))

        actual = self.provision(stand_ins, DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertIn('"iOS Team Provisioning Profile: *" includes this iPhone (PHONE)', actual.stdout)

    def test_another_apps_profile_that_includes_the_phone_fails(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.other", ["PHONE"]))

        actual = self.provision(stand_ins, DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 1)
        self.assertIn("No provisioning profile includes this iPhone (PHONE)", actual.stderr)

    def test_a_profile_without_the_apps_capability_fails_naming_the_entitlements(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("*", ["PHONE"]))
        entitlements = entitlements_file(stand_ins, HEALTHKIT)

        actual = run([PROVISION, "xcode/App.xcodeproj", "App", "com.example.app", "PHONE", entitlements], stand_ins.environment(DEVELOPMENT_TEAM="TEAM123"))

        self.assertEqual(actual.returncode, 1)
        self.assertIn("No provisioning profile includes this iPhone (PHONE) and grants the app's entitlements yet.", actual.stderr)

    def test_the_apps_profile_with_its_capability_succeeds(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"], HEALTHKIT))
        entitlements = entitlements_file(stand_ins, HEALTHKIT)

        actual = run([PROVISION, "xcode/App.xcodeproj", "App", "com.example.app", "PHONE", entitlements], stand_ins.environment(DEVELOPMENT_TEAM="TEAM123"))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertIn('"iOS Team Provisioning Profile: com.example.app" includes this iPhone (PHONE)', actual.stdout)

    def test_developer_mode_off_is_reported_without_building(self):
        stand_ins = StandIns(self, devices=[device("PHONE", developer_mode="disabled")])

        actual = self.provision(stand_ins, DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 1)
        self.assertIn("Developer Mode is off", actual.stderr)
        self.assertEqual(stand_ins.calls("xcodebuild-calls"), [])

    def test_xcodebuild_naming_developer_mode_is_reported_as_developer_mode(self):
        stand_ins = StandIns(self, devices=[device("PHONE", developer_mode=None)])
        (stand_ins.work / "xcodebuild-output").write_text("error: To use PHONE for development, enable Developer Mode in Settings.\n")

        actual = self.provision(stand_ins, DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 1)
        self.assertIn("Developer Mode is off", actual.stderr)

    def test_a_profile_without_the_phone_fails_showing_xcodebuilds_errors(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["OTHER"]))
        (stand_ins.work / "xcodebuild-output").write_text("note: something\nerror: No Account for Team \"TEAM123\".\n")

        actual = self.provision(stand_ins, DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 1)
        self.assertIn('error: No Account for Team "TEAM123".', actual.stderr)
        self.assertIn("No provisioning profile includes this iPhone (PHONE)", actual.stderr)

    def test_an_embedded_watch_app_with_its_own_profile_succeeds(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"]))
        (stand_ins.work / "watch.mobileprovision").write_bytes(profile("com.example.app.watchkitapp", ["PHONE"]))

        actual = self.provision(stand_ins, "com.example.app.watchkitapp", DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertIn('"iOS Team Provisioning Profile: com.example.app.watchkitapp" signs com.example.app.watchkitapp', actual.stdout)
        self.assertIn("Next: just phone-install", actual.stdout)

    def test_an_embedded_watch_app_the_wildcard_signs_succeeds_beside_the_apps_own_profile(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"]))
        (stand_ins.work / "wildcard.mobileprovision").write_bytes(profile("*", ["PHONE"]))

        actual = self.provision(stand_ins, "com.example.app.watchkitapp", DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertIn('"iOS Team Provisioning Profile: *" signs com.example.app.watchkitapp', actual.stdout)
        self.assertIn('"iOS Team Provisioning Profile: com.example.app" includes this iPhone (PHONE)', actual.stdout)

    def test_the_apps_entitlements_and_an_embedded_watch_app_are_each_checked_against_their_own_profile(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"], HEALTHKIT))
        (stand_ins.work / "wildcard.mobileprovision").write_bytes(profile("*", ["PHONE"]))
        entitlements = entitlements_file(stand_ins, HEALTHKIT)

        actual = run(
            [PROVISION, "xcode/App.xcodeproj", "App", "com.example.app", "PHONE", entitlements, "com.example.app.watchkitapp"],
            stand_ins.environment(DEVELOPMENT_TEAM="TEAM123"),
        )

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertIn('"iOS Team Provisioning Profile: *" signs com.example.app.watchkitapp', actual.stdout)
        self.assertIn('"iOS Team Provisioning Profile: com.example.app" includes this iPhone (PHONE)', actual.stdout)

    def test_an_embedded_watch_app_without_a_profile_fails_naming_it_and_how_to_make_it(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])
        (stand_ins.work / "made.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"]))

        actual = self.provision(stand_ins, "com.example.app.watchkitapp", DEVELOPMENT_TEAM="TEAM123")

        self.assertEqual(actual.returncode, 1)
        self.assertIn('com.example.app.watchkitapp needs "iOS Team Provisioning Profile: com.example.app.watchkitapp"', actual.stderr)
        self.assertIn("Open xcode/App.xcodeproj, pick the App scheme and this iPhone", actual.stderr)
        self.assertIn("for team TEAM123", actual.stderr)
        self.assertNotIn("Next: just phone-install", actual.stdout)

    def test_no_team_fails_saying_where_one_comes_from(self):
        stand_ins = StandIns(self, devices=[device("PHONE")])

        actual = self.provision(stand_ins)

        self.assertEqual(actual.returncode, 1)
        self.assertIn("set DEVELOPMENT_TEAM", actual.stderr)
        self.assertEqual(stand_ins.calls("xcodebuild-calls"), [])


class SigningProfileTests(unittest.TestCase):
    def signing_profile(self, stand_ins, *profiles, udid="PHONE", identifier="com.example.app"):
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        for index, contents in enumerate(profiles):
            (directory / f"{index}.mobileprovision").write_bytes(contents)
        return run([SIGNING_PROFILE, identifier, udid], stand_ins.environment())

    def test_the_bundle_identifiers_profile_that_includes_the_phone_is_app(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(stand_ins, profile("com.example.app", ["PHONE"]))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "app\n")

    def test_the_wildcard_profile_that_includes_the_phone_is_wildcard(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(stand_ins, profile("*", ["OTHER", "PHONE"]))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "wildcard\n")

    def test_the_bundle_identifiers_profile_comes_first_when_both_include_the_phone(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(stand_ins, profile("*", ["PHONE"]), profile("com.example.app", ["PHONE"]))

        self.assertEqual(actual.stdout, "app\n")

    def test_the_wildcard_profile_is_taken_when_the_bundle_identifiers_lacks_the_phone(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(stand_ins, profile("com.example.app", ["OTHER"]), profile("*", ["PHONE"]))

        self.assertEqual(actual.stdout, "wildcard\n")

    def test_no_profile_that_includes_the_phone_fails_naming_phone_provision(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(stand_ins, profile("com.example.other", ["PHONE"]), profile("*", ["OTHER"]))

        self.assertEqual(actual.returncode, 1)
        self.assertEqual(actual.stdout, "")
        self.assertIn("No provisioning profile includes this iPhone (PHONE). Run just phone-provision first.", actual.stderr)

    def test_with_the_apps_entitlements_its_profile_that_grants_them_is_app(self):
        stand_ins = StandIns(self)
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        (directory / "app.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"], HEALTHKIT))
        entitlements = entitlements_file(stand_ins, HEALTHKIT)

        actual = run([SIGNING_PROFILE, "com.example.app", "PHONE", entitlements], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "app\n")

    def test_a_profile_granting_every_icloud_service_and_the_apps_container_is_app(self):
        stand_ins = StandIns(self)
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        (directory / "app.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"], {**HEALTHKIT, **ICLOUD_GRANTED}))
        entitlements = entitlements_file(stand_ins, {**HEALTHKIT, **ICLOUD})

        actual = run([SIGNING_PROFILE, "com.example.app", "PHONE", entitlements], stand_ins.environment())

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(actual.stdout, "app\n")

    def test_a_profile_granting_every_icloud_service_but_another_container_is_passed_over(self):
        stand_ins = StandIns(self)
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        granted = {**ICLOUD_GRANTED, "com.apple.developer.icloud-container-identifiers": ["iCloud.com.example.other"]}
        (directory / "app.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"], granted))
        entitlements = entitlements_file(stand_ins, ICLOUD)

        actual = run([SIGNING_PROFILE, "com.example.app", "PHONE", entitlements], stand_ins.environment())

        self.assertEqual(actual.returncode, 1)
        self.assertEqual(actual.stdout, "")

    def test_with_the_apps_entitlements_profiles_that_lack_them_are_passed_over_saying_so(self):
        stand_ins = StandIns(self)
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        (directory / "app.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"]))
        (directory / "wildcard.mobileprovision").write_bytes(profile("*", ["PHONE"]))
        entitlements = entitlements_file(stand_ins, HEALTHKIT)

        actual = run([SIGNING_PROFILE, "com.example.app", "PHONE", entitlements], stand_ins.environment())

        self.assertEqual(actual.returncode, 1)
        self.assertEqual(actual.stdout, "")
        self.assertIn(f"No provisioning profile includes this iPhone (PHONE) and grants the app's entitlements ({entitlements}).", actual.stderr)

    def test_a_list_entitlement_is_granted_by_a_profile_whose_list_holds_every_item(self):
        stand_ins = StandIns(self)
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        granted = {"com.apple.developer.healthkit": True, "com.apple.developer.healthkit.access": ["health-records"]}
        (directory / "app.mobileprovision").write_bytes(profile("com.example.app", ["PHONE"], granted))
        entitlements = entitlements_file(stand_ins, {"com.apple.developer.healthkit": True, "com.apple.developer.healthkit.access": []})

        actual = run([SIGNING_PROFILE, "com.example.app", "PHONE", entitlements], stand_ins.environment())

        self.assertEqual(actual.stdout, "app\n")
    def test_a_watch_app_without_a_profile_fails_naming_the_missing_one_and_phone_provision(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(stand_ins, profile("com.example.app", ["PHONE"]), identifier="com.example.app.watchkitapp")

        self.assertEqual(actual.returncode, 1)
        self.assertEqual(actual.stdout, "")
        self.assertIn('"iOS Team Provisioning Profile: com.example.app.watchkitapp"', actual.stderr)
        self.assertIn("Run just phone-provision first.", actual.stderr)

    def test_a_watch_apps_own_profile_that_includes_the_phone_is_app(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(
            stand_ins, profile("*", ["PHONE"]), profile("com.example.app.watchkitapp", ["PHONE"]), identifier="com.example.app.watchkitapp"
        )

        self.assertEqual(actual.stdout, "app\n")

    def test_a_watch_app_with_only_the_wildcard_is_wildcard_whatever_the_iphone_app_has(self):
        stand_ins = StandIns(self)

        actual = self.signing_profile(
            stand_ins, profile("com.example.app", ["PHONE"]), profile("*", ["PHONE"]), identifier="com.example.app.watchkitapp"
        )

        self.assertEqual(actual.stdout, "wildcard\n")

    def test_without_a_udid_the_connected_iphone_is_used(self):
        stand_ins = StandIns(self, devices=[device("SIM", reality="simulated"), device("PHONE")])
        directory = stand_ins.home / "Library/MobileDevice/Provisioning Profiles"
        directory.mkdir(parents=True)
        (directory / "wildcard.mobileprovision").write_bytes(profile("*", ["PHONE"]))

        actual = run([SIGNING_PROFILE, "com.example.app"], stand_ins.environment())

        self.assertEqual(actual.stdout, "wildcard\n")


if __name__ == "__main__":
    unittest.main()
