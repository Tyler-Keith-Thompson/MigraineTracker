"""Tests of `just testflight`'s and `just app-store-metadata`'s scripts against a stand-in `security` and `date` and scratch git
repositories. No Keychain, App Store Connect or real clock is involved.

The stand-in `security` answers `find-generic-password -w -s <service> -a <account>` with the
contents of `<work>/keychain/<service>` when the account is the one in `<work>/keychain-account`, as
security prints a password asked for with -w, and fails as security does otherwise. The stand-in
`date` prints `<work>/now` when asked for the UTC time as YYYYMMDDHHMM. The stand-in `xcrun`
answers `cktool export-schema ... --environment <env> --output-file <file>` by copying
`<work>/schema-<env>` to the file when CLOUDKIT_MANAGEMENT_TOKEN in its environment is
`<work>/valid-token`, and fails as a refused token does otherwise; it appends its arguments to
`<work>/xcrun-calls`.
"""

import json
import os
import pathlib
import re
import stat
import subprocess
import tempfile
import unittest

HERE = pathlib.Path("tools/testflight").resolve()
CHECK_CREDENTIALS = HERE / "check-credentials.sh"
BUILD_NUMBER = HERE / "build-number.sh"
CHANGELOG = HERE / "changelog.sh"
CHECK_CLOUDKIT_SCHEMA = HERE / "check-cloudkit-schema.py"
CHECK_LISTING = HERE / "check-listing.py"
APP_STORE_METADATA = HERE / "app-store-metadata.sh"

STAND_IN_SECURITY = """#!/usr/bin/env bash
if [[ "$1 $2 $3" == "find-generic-password -w -s" && "$6" == "$(cat "{work}/keychain-account" 2>/dev/null)" && -f "{work}/keychain/$4" ]]; then
    cat "{work}/keychain/$4"
    exit 0
fi
echo "security: SecKeychainSearchCopyNext: The specified item could not be found in the keychain." >&2
exit 44
"""

STAND_IN_DATE = """#!/usr/bin/env bash
if [[ "$*" == "-u +%Y%m%d%H%M" ]]; then cat "{work}/now"; exit 0; fi
exec /bin/date "$@"
"""

STAND_IN_XCRUN = """#!/usr/bin/env bash
echo "$*" >>"{work}/xcrun-calls"
if [[ -f "{work}/offline" ]]; then
    echo "Error: The Internet connection appears to be offline." >&2
    exit 1
fi
if [[ "$1 $2" != "cktool export-schema" || "${{CLOUDKIT_MANAGEMENT_TOKEN:-}}" != "$(cat "{work}/valid-token")" ]]; then
    echo "Error: HTTP 401 Unauthorized: authentication failed for token ${{CLOUDKIT_MANAGEMENT_TOKEN:-}}" >&2
    exit 1
fi
while [[ $# -gt 0 ]]; do
    case "$1" in
        --environment) environment=$2; shift ;;
        --output-file) output=$2; shift ;;
    esac
    shift
done
cp "{work}/schema-$environment" "$output"
"""

SCHEMA = """DEFINE SCHEMA

    RECORD TYPE Device (
        "___createTime" TIMESTAMP,
        "___modTime"    TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        firstSeen       TIMESTAMP,
        kind            STRING,
        publicKey       BYTES,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );

    RECORD TYPE SealedRecord (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        keyIdentifier   BYTES,
        layout          INT64 QUERYABLE SORTABLE,
        payload         BYTES,
        tags            LIST<STRING>,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );

    RECORD TYPE Users (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE,
        roles           LIST<INT64>,
        GRANT WRITE TO "_creator",
        GRANT READ TO "_world"
    );

    RECORD TYPE WrappedKey (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        device          STRING,
        envelope        BYTES,
        keyIdentifier   BYTES,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );
"""

TOKEN = "SECRET-CLOUDKIT-TOKEN-1234"

ASC_KEY = ["headfront-asc-key-id", "headfront-asc-key-p8", "headfront-asc-issuer-id"]
CONTACT = ["first-name", "last-name", "email", "phone"]
ENVIRONMENT = {
    "HEADFRONT_ASC_KEY_ID": "SECRET-ENV-KEY-ID",
    "HEADFRONT_ASC_ISSUER_ID": "SECRET-ENV-ISSUER",
    "HEADFRONT_ASC_KEY_P8": "SECRET-ENV-P8",
    "HEADFRONT_BETA_CONTACT_FIRST_NAME": "Ada",
    "HEADFRONT_BETA_CONTACT_LAST_NAME": "Lovelace",
    "HEADFRONT_BETA_CONTACT_EMAIL": "ada@example.com",
    "HEADFRONT_BETA_CONTACT_PHONE": "+1 555 0100",
}


class StandIns:
    """A directory of stand-in tools, a Keychain for them to read and a scratch repository."""

    def __init__(self, test, now="202612231530"):
        self.work = pathlib.Path(tempfile.mkdtemp())
        test.addCleanup(subprocess.run, ["rm", "-rf", str(self.work)])
        (self.work / "keychain").mkdir()
        (self.work / "keychain-account").write_text("tester")
        (self.work / "now").write_text(now + "\n")
        bin_dir = self.work / "bin"
        bin_dir.mkdir()
        for name, body in [("security", STAND_IN_SECURITY), ("date", STAND_IN_DATE), ("xcrun", STAND_IN_XCRUN)]:
            path = bin_dir / name
            path.write_text(body.format(work=self.work))
            path.chmod(path.stat().st_mode | stat.S_IXUSR)
        self.home = self.work / "home"
        self.home.mkdir()
        self.repository = self.work / "repository"
        self.repository.mkdir()
        self.path = f"{bin_dir}:{os.environ.get('PATH', '/usr/bin:/bin')}"

    def store(self, service, value="stand-in"):
        (self.work / "keychain" / service).write_text(value + "\n")

    def environment(self, **extra):
        return {
            "PATH": self.path,
            "HOME": str(self.home),
            "USER": "tester",
            "GIT_AUTHOR_NAME": "Tester",
            "GIT_AUTHOR_EMAIL": "tester@example.com",
            "GIT_COMMITTER_NAME": "Tester",
            "GIT_COMMITTER_EMAIL": "tester@example.com",
            "GIT_CONFIG_NOSYSTEM": "1",
            **extra,
        }

    def git(self, *arguments):
        subprocess.run(["git", "-C", str(self.repository), *arguments], env=self.environment(), check=True, capture_output=True)

    def commit(self, subject, *paragraphs, files=()):
        for name in files:
            path = self.repository / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f"{subject}\n")
            self.git("add", name)
        self.git("commit", "--allow-empty", "-q", "-m", subject, *(argument for paragraph in paragraphs for argument in ("-m", paragraph)))


def run(arguments, environment):
    return subprocess.run(["bash", *map(str, arguments)], env=environment, capture_output=True, text=True, timeout=60)


class CheckCredentialsTests(unittest.TestCase):
    def test_with_the_key_and_the_contact_stored_it_prints_nothing_and_succeeds(self):
        stand_ins = StandIns(self)
        for service in ASC_KEY + [f"headfront-beta-contact-{field}" for field in CONTACT]:
            stand_ins.store(service)

        actual = run([CHECK_CREDENTIALS], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr), (0, "", ""))

    def test_with_no_key_stored_it_names_just_asc_key_in_one_line_and_fails(self):
        stand_ins = StandIns(self)
        for field in CONTACT:
            stand_ins.store(f"headfront-beta-contact-{field}")
        expected = "No App Store Connect API key in the Keychain (headfront-asc-key-id is missing, and HEADFRONT_ASC_KEY_ID isn't set): run just asc-key first.\n"

        actual = run([CHECK_CREDENTIALS], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr), (1, "", expected))

    def test_each_part_of_the_key_missing_names_just_asc_key(self):
        for missing in ASC_KEY:
            with self.subTest(missing=missing):
                stand_ins = StandIns(self)
                for service in ASC_KEY + [f"headfront-beta-contact-{field}" for field in CONTACT]:
                    if service != missing:
                        stand_ins.store(service)

                actual = run([CHECK_CREDENTIALS], stand_ins.environment())

                self.assertEqual(actual.returncode, 1)
                self.assertEqual(len(actual.stderr.splitlines()), 1)
                self.assertIn(missing, actual.stderr)
                self.assertIn("run just asc-key first", actual.stderr)

    def test_a_key_stored_for_another_user_counts_as_missing(self):
        stand_ins = StandIns(self)
        for service in ASC_KEY + [f"headfront-beta-contact-{field}" for field in CONTACT]:
            stand_ins.store(service)

        actual = run([CHECK_CREDENTIALS], stand_ins.environment(USER="someone-else"))

        self.assertEqual(actual.returncode, 1)
        self.assertIn("run just asc-key first", actual.stderr)

    def test_an_empty_key_counts_as_missing(self):
        stand_ins = StandIns(self)
        for service in ASC_KEY + [f"headfront-beta-contact-{field}" for field in CONTACT]:
            stand_ins.store(service, "" if service == "headfront-asc-key-p8" else "stand-in")

        actual = run([CHECK_CREDENTIALS], stand_ins.environment())

        self.assertEqual(actual.returncode, 1)
        self.assertIn("headfront-asc-key-p8 is missing", actual.stderr)

    def test_with_the_key_but_no_contact_it_names_just_beta_contact_in_one_line_and_fails(self):
        stand_ins = StandIns(self)
        for service in ASC_KEY:
            stand_ins.store(service)
        expected = "No Beta App Review contact in the Keychain (headfront-beta-contact-first-name is missing, and HEADFRONT_BETA_CONTACT_FIRST_NAME isn't set): run just beta-contact first.\n"

        actual = run([CHECK_CREDENTIALS], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr), (1, "", expected))

    def test_the_environment_stands_in_for_the_contact(self):
        stand_ins = StandIns(self)
        for service in ASC_KEY:
            stand_ins.store(service)
        contact = {
            "HEADFRONT_BETA_CONTACT_FIRST_NAME": "Ada",
            "HEADFRONT_BETA_CONTACT_LAST_NAME": "Lovelace",
            "HEADFRONT_BETA_CONTACT_EMAIL": "ada@example.com",
            "HEADFRONT_BETA_CONTACT_PHONE": "+1 555 0100",
        }

        actual = run([CHECK_CREDENTIALS], stand_ins.environment(**contact))

        self.assertEqual((actual.returncode, actual.stderr), (0, ""))

    def test_the_environment_alone_stands_in_for_the_whole_keychain(self):
        stand_ins = StandIns(self)

        actual = run([CHECK_CREDENTIALS], stand_ins.environment(**ENVIRONMENT))

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr), (0, "", ""))

    def test_each_variable_of_the_key_missing_from_the_environment_and_the_keychain_names_it(self):
        for missing in ["HEADFRONT_ASC_KEY_ID", "HEADFRONT_ASC_ISSUER_ID", "HEADFRONT_ASC_KEY_P8"]:
            with self.subTest(missing=missing):
                stand_ins = StandIns(self)
                environment = {name: value for name, value in ENVIRONMENT.items() if name != missing}

                actual = run([CHECK_CREDENTIALS], stand_ins.environment(**environment))

                self.assertEqual(actual.returncode, 1)
                self.assertEqual(len(actual.stderr.splitlines()), 1)
                self.assertIn(f"{missing} isn't set", actual.stderr)
                self.assertIn("run just asc-key first", actual.stderr)

    def test_an_empty_variable_falls_back_to_the_keychain(self):
        stand_ins = StandIns(self)
        stand_ins.store("headfront-asc-key-p8")
        environment = {**ENVIRONMENT, "HEADFRONT_ASC_KEY_P8": ""}

        actual = run([CHECK_CREDENTIALS], stand_ins.environment(**environment))

        self.assertEqual((actual.returncode, actual.stderr), (0, ""))

    def test_an_empty_variable_with_nothing_in_the_keychain_counts_as_missing(self):
        stand_ins = StandIns(self)
        environment = {**ENVIRONMENT, "HEADFRONT_BETA_CONTACT_PHONE": ""}

        actual = run([CHECK_CREDENTIALS], stand_ins.environment(**environment))

        self.assertEqual(actual.returncode, 1)
        self.assertIn("HEADFRONT_BETA_CONTACT_PHONE isn't set", actual.stderr)
        self.assertIn("run just beta-contact first", actual.stderr)

    def test_it_never_prints_a_value_from_the_environment(self):
        stand_ins = StandIns(self)
        environment = {name: value for name, value in ENVIRONMENT.items() if name != "HEADFRONT_BETA_CONTACT_PHONE"}

        actual = run([CHECK_CREDENTIALS], stand_ins.environment(**environment))

        self.assertEqual(actual.returncode, 1)
        for value in environment.values():
            self.assertNotIn(value, actual.stdout + actual.stderr)

    def test_it_never_prints_a_stored_value(self):
        stand_ins = StandIns(self)
        stand_ins.store("headfront-asc-key-id", "SECRET-KEY-ID")

        actual = run([CHECK_CREDENTIALS], stand_ins.environment())

        self.assertNotIn("SECRET-KEY-ID", actual.stdout + actual.stderr)


class BuildNumberTests(unittest.TestCase):
    def test_with_no_upload_tagged_it_is_the_utc_time_as_yyyymmddhhmm(self):
        stand_ins = StandIns(self, now="202612231530")
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")

        actual = run([BUILD_NUMBER, stand_ins.repository], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout), (0, "202612231530\n"), actual.stderr)

    def test_the_real_clock_gives_twelve_digits(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")
        environment = stand_ins.environment(PATH=os.environ.get("PATH", "/usr/bin:/bin"))

        actual = run([BUILD_NUMBER, stand_ins.repository], environment)

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertRegex(actual.stdout, r"^20[0-9]{10}\n$")

    def test_an_earlier_upload_leaves_it_at_the_time(self):
        stand_ins = StandIns(self, now="202612231530")
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")
        stand_ins.git("tag", "testflight/202612220900")

        actual = run([BUILD_NUMBER, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, "202612231530\n")

    def test_an_upload_in_the_same_minute_makes_it_one_more(self):
        stand_ins = StandIns(self, now="202612231530")
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")
        stand_ins.git("tag", "testflight/202612231530")

        actual = run([BUILD_NUMBER, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, "202612231531\n")

    def test_a_clock_set_back_still_gives_one_more_than_the_highest_upload(self):
        stand_ins = StandIns(self, now="202612231530")
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")
        for build in ["202612240800", "202612241200", "202612231000"]:
            stand_ins.git("tag", f"testflight/{build}")

        actual = run([BUILD_NUMBER, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, "202612241201\n")

    def test_tags_that_are_not_build_numbers_are_passed_over(self):
        stand_ins = StandIns(self, now="202612231530")
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")
        for tag in ["testflight/999999999999-rc", "testflight/latest", "v999999999999"]:
            stand_ins.git("tag", tag)

        actual = run([BUILD_NUMBER, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, "202612231530\n")

    def test_each_number_is_greater_than_the_last_when_every_upload_is_tagged(self):
        stand_ins = StandIns(self, now="202612231530")
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - First")
        numbers = []
        for _ in range(3):
            number = run([BUILD_NUMBER, stand_ins.repository], stand_ins.environment()).stdout.strip()
            stand_ins.git("tag", f"testflight/{number}")
            numbers.append(int(number))

        actual = numbers

        self.assertEqual(actual, [202612231530, 202612231531, 202612231532])


class ChangelogTests(unittest.TestCase):
    def test_each_item_since_the_last_upload_is_one_line_from_its_newest_tester_trailer_with_its_key(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-1: shipped before.", "Tester: New: Something old.")
        stand_ins.git("tag", "testflight/202612220900")
        stand_ins.commit("[main] - MT-2: BackdatedStart rounds down. More.", "Tester: New: Adding a past migraine takes two taps.\nCo-Authored-By: Someone <someone@example.com>", files=["Sources/A.swift"])
        stand_ins.commit("[main] - MT-2: the confirmation steps by five minutes.", files=["Sources/B.swift"])
        stand_ins.commit("[main] - MT-2: one tap, with Undo.", "Tester: New: Adding a past migraine takes one tap, with Undo", files=["Sources/C.swift"])
        expected = "New\n- Adding a past migraine takes one tap, with Undo. (MT-2)\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout), (0, expected), actual.stderr)

    def test_the_lines_are_grouped_under_new_improved_and_fixed_newest_first(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-1: a.", "Tester: Fixed: The chart no longer flickers.")
        stand_ins.commit("[main] - MT-2: b.", "Tester: New: Hunches.")
        stand_ins.commit("[main] - MT-3: c.", "Tester: improved: Insights reads faster.")
        stand_ins.commit("[main] - MT-4: d.", "Tester: New: Medications in predictions. (MT-4)")
        expected = "New\n- Medications in predictions. (MT-4)\n- Hunches. (MT-2)\n\nImproved\n- Insights reads faster. (MT-3)\n\nFixed\n- The chart no longer flickers. (MT-1)\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, expected, actual.stderr)

    def test_work_testers_never_see_is_gathered_in_one_behind_the_scenes_line(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-31: the history scrolls.", files=["Sources/History.swift"])
        stand_ins.commit("[main] - MT-131: CI boots the simulators.", files=[".github/workflows/deploy.yml", "tools/boot.sh"])
        stand_ins.commit("[main] - MT-119: snapshots re-recorded.", files=["Tests/XTests/__Snapshots__/a.png", "justfile"])
        stand_ins.commit("[main] - MT-120: logging plumbing.", "Tester: none", files=["Sources/Logging.swift"])
        stand_ins.commit("[main] - bump the template.", files=["scripts/modules.py"])
        expected = "Improved\n- The history scrolls. (MT-31)\n\nBehind the scenes: 4 changes to how Headfront is built and tested (MT-119, MT-120, MT-131).\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, expected, actual.stderr)

    def test_an_item_touching_the_app_as_well_as_the_tooling_is_shown(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-5: settings lists the pages.", files=["Sources/Settings.swift", "Tests/SettingsTests/A.swift"])
        stand_ins.commit("[main] - MT-5: its snapshots.", files=["Tests/SettingsTests/B.swift"])
        expected = "Improved\n- Settings lists the pages. (MT-5)\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, expected, actual.stderr)

    def test_a_commit_without_a_tester_line_falls_back_to_its_cleaned_subject(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - Keyless change, at length. More.")
        stand_ins.commit("[main] - MT-95, step 1: a drawer entry lists doses. Then more.")
        stand_ins.commit("[main] - MT-3: fix the sync after a relaunch")
        stand_ins.commit("[main] - MT-4: version 0.1.2 reads the barometer")
        expected = "Improved\n- Version 0.1.2 reads the barometer. (MT-4)\n- A drawer entry lists doses. (MT-95)\n- Keyless change, at length.\n\nFixed\n- Fix the sync after a relaunch. (MT-3)\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, expected, actual.stderr)

    def test_a_tester_line_without_a_group_goes_under_improved(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-6: x.", "Tester: Home reads more clearly.")
        expected = "Improved\n- Home reads more clearly. (MT-6)\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, expected, actual.stderr)

    def test_with_no_upload_tagged_it_has_notes_for_the_last_twenty_commits(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        for number in range(1, 26):
            stand_ins.commit(f"[main] - MT-{number}: change {number}.")

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment()).stdout.splitlines()

        self.assertEqual((len(actual), actual[0], actual[1], actual[-1]), (21, "Improved", "- Change 25. (MT-25)", "- Change 6. (MT-6)"))

    def test_notes_over_four_thousand_characters_are_cut_from_the_bottom_ending_in_the_count_left_out(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-99: shipped.")
        stand_ins.git("tag", "testflight/202612220900")
        stand_ins.commit("[main] - MT-100: CI.", files=["tools/a.sh"])
        for number in range(1, 21):
            stand_ins.commit(f"[main] - MT-{number}: x.", "Tester: Fixed: " + "x" * 280)
        for number in range(21, 26):
            stand_ins.commit(f"[main] - MT-{number}: y.", "Tester: New: " + "y" * 280)

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment()).stdout.rstrip("\n")

        lines = actual.splitlines()
        shown = [line for line in lines if line.startswith("- ")]
        self.assertLessEqual(len(actual), 4000)
        self.assertEqual(lines[0], "New")
        self.assertEqual(lines[-1], f"\u2026and {26 - len(shown)} smaller changes.")
        self.assertTrue(shown[-1].endswith(f"(MT-{21 - (len(shown) - 5)})"))
        self.assertTrue(all("y" * 50 in line for line in shown[:5]))
        self.assertNotIn("Behind the scenes", actual)

    def test_a_line_longer_than_three_hundred_characters_is_cut_short(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-7: x.", "Tester: New: " + "z" * 5000)
        expected = "New\n- Z" + "z" * 298 + "\u2026 (MT-7)\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, expected, actual.stderr)

    def test_with_nothing_since_the_last_upload_it_says_fixes_and_improvements(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-1: shipped.")
        stand_ins.git("tag", "testflight/202612220900")

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, "Fixes and improvements.\n")


class CheckCloudKitSchemaTests(unittest.TestCase):
    def stand_ins(self, production=SCHEMA, development=SCHEMA):
        stand_ins = StandIns(self)
        (stand_ins.work / "valid-token").write_text(TOKEN)
        (stand_ins.work / "schema-development").write_text(development)
        (stand_ins.work / "schema-production").write_text(production)
        return stand_ins

    def check(self, stand_ins, **environment):
        return subprocess.run(
            ["python3", "-I", str(CHECK_CLOUDKIT_SCHEMA)],
            env=stand_ins.environment(DEVELOPMENT_TEAM="TEAM123", **environment),
            capture_output=True,
            text=True,
            timeout=60,
        )

    def test_a_production_schema_with_every_type_field_and_index_passes(self):
        stand_ins = self.stand_ins()

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual((actual.returncode, actual.stderr), (0, ""))
        self.assertIn("4 record types", actual.stdout)

    def test_it_exports_both_environments_of_the_apps_container_for_the_team(self):
        stand_ins = self.stand_ins()

        self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)
        actual = (stand_ins.work / "xcrun-calls").read_text().splitlines()

        self.assertEqual(len(actual), 2)
        for call, environment in zip(actual, ["development", "production"]):
            self.assertIn("cktool export-schema --team-id TEAM123 --container-id iCloud.io.github.tyler-keith-thompson.migrainetracker", call)
            self.assertIn(f"--environment {environment}", call)

    def test_more_in_production_than_development_still_passes(self):
        production = SCHEMA + "\n    RECORD TYPE Retired (\n        old STRING,\n        GRANT READ TO \"_world\"\n    );\n"
        stand_ins = self.stand_ins(production=production.replace("kind            STRING,", "kind            STRING QUERYABLE,"))

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 0, actual.stderr)

    def test_the_token_from_the_keychain_stands_in_for_the_environment(self):
        stand_ins = self.stand_ins()
        stand_ins.store("headfront-cloudkit-management-token", TOKEN)

        actual = self.check(stand_ins)

        self.assertEqual(actual.returncode, 0, actual.stderr)

    def test_a_production_schema_without_a_record_type_fails_naming_it_and_saying_to_deploy(self):
        start = SCHEMA.index("    RECORD TYPE WrappedKey")
        stand_ins = self.stand_ins(production=SCHEMA[:start])

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 1)
        self.assertIn("  - record type WrappedKey\n", actual.stderr)
        self.assertIn("Deploy the CloudKit schema to Production in the CloudKit Console", actual.stderr)

    def test_a_production_schema_without_a_field_fails_naming_it_and_saying_to_deploy(self):
        stand_ins = self.stand_ins(production=SCHEMA.replace("        payload         BYTES,\n", ""))

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 1)
        self.assertIn("  - field SealedRecord.payload (BYTES)\n", actual.stderr)
        self.assertNotIn("record type", actual.stderr)
        self.assertIn("Deploy the CloudKit schema to Production in the CloudKit Console", actual.stderr)

    def test_a_production_schema_without_an_index_fails_naming_it(self):
        stand_ins = self.stand_ins(production=SCHEMA.replace("layout          INT64 QUERYABLE SORTABLE,", "layout          INT64 QUERYABLE,"))

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 1)
        self.assertIn("  - index SORTABLE on SealedRecord.layout\n", actual.stderr)

    def test_a_field_of_another_type_in_production_fails_naming_both(self):
        stand_ins = self.stand_ins(production=SCHEMA.replace("tags            LIST<STRING>,", "tags            LIST<INT64>,"))

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 1)
        self.assertIn("  - field SealedRecord.tags is LIST<INT64> in Production, LIST<STRING> in Development\n", actual.stderr)

    def test_with_no_token_anywhere_it_says_it_skipped_in_one_line_and_succeeds(self):
        stand_ins = self.stand_ins()

        actual = self.check(stand_ins)

        self.assertEqual((actual.returncode, actual.stderr), (0, ""))
        self.assertEqual(len(actual.stdout.splitlines()), 1)
        self.assertIn("Skipped the CloudKit Production schema check", actual.stdout)
        self.assertFalse((stand_ins.work / "xcrun-calls").exists())

    def test_an_empty_token_variable_with_nothing_in_the_keychain_skips(self):
        stand_ins = self.stand_ins()

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN="")

        self.assertEqual(actual.returncode, 0)
        self.assertIn("Skipped", actual.stdout)

    def test_a_refused_token_fails_saying_so_without_printing_the_token(self):
        stand_ins = self.stand_ins()
        refused = "SECRET-REFUSED-TOKEN-5678"

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=refused)

        self.assertEqual(actual.returncode, 2)
        self.assertIn("CloudKit refused the management token", actual.stderr)
        self.assertIn("just cloudkit-token", actual.stderr)
        self.assertNotIn(refused, actual.stdout + actual.stderr)

    def test_cloudkit_out_of_reach_fails_with_its_own_message(self):
        stand_ins = self.stand_ins()
        (stand_ins.work / "offline").write_text("")

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 2)
        self.assertIn("cktool couldn't export the development CloudKit schema", actual.stderr)
        self.assertNotIn("refused", actual.stderr)

    def test_the_token_never_reaches_cktools_arguments_or_the_output(self):
        start = SCHEMA.index("    RECORD TYPE WrappedKey")
        stand_ins = self.stand_ins(production=SCHEMA[:start])

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)
        calls = (stand_ins.work / "xcrun-calls").read_text()

        self.assertNotIn(TOKEN, calls + actual.stdout + actual.stderr)

    def test_a_development_schema_with_no_record_type_fails_rather_than_passing(self):
        stand_ins = self.stand_ins(development="DEFINE SCHEMA\n")

        actual = self.check(stand_ins, HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN)

        self.assertEqual(actual.returncode, 2)
        self.assertIn("holds no record type", actual.stderr)

    def test_with_no_team_and_no_certificate_it_fails_saying_to_set_development_team(self):
        stand_ins = self.stand_ins()

        actual = subprocess.run(
            ["python3", "-I", str(CHECK_CLOUDKIT_SCHEMA)],
            env=stand_ins.environment(HEADFRONT_CLOUDKIT_MANAGEMENT_TOKEN=TOKEN),
            capture_output=True,
            text=True,
            timeout=60,
        )

        self.assertEqual(actual.returncode, 2)
        self.assertIn("set DEVELOPMENT_TEAM", actual.stderr)


STAND_IN_BUNDLE = """#!/usr/bin/env bash
echo "$*" >>"{work}/bundle-calls"
exit 0
"""

LISTING_TEXTS = {
    "name.txt": "Headfront",
    "subtitle.txt": "Your migraines and the weather",
    "description.txt": "Headfront keeps a history of the air pressure where you are.",
    "keywords.txt": "headache,barometer",
    "promotional_text.txt": "Log a migraine with one tap.",
    "support_url.txt": "https://example.com/support",
    "marketing_url.txt": "https://example.com",
    "privacy_url.txt": "https://example.com/privacy",
}
PRIVACY = [{"category": "CRASH_DATA", "purposes": ["ANALYTICS"], "data_protections": ["DATA_NOT_LINKED_TO_YOU"]}]


def png(width, height):
    return b"\x89PNG\r\n\x1a\n" + b"\x00\x00\x00\x0dIHDR" + width.to_bytes(4, "big") + height.to_bytes(4, "big") + b"\x08\x06\x00\x00\x00"


class Listing:
    """A scratch fastlane directory holding a listing that passes, for a test to break one part of."""

    def __init__(self, test):
        self.root = pathlib.Path(tempfile.mkdtemp())
        test.addCleanup(subprocess.run, ["rm", "-rf", str(self.root)])
        self.fastlane = self.root / "fastlane"
        self.language = self.fastlane / "metadata" / "en-US"
        self.language.mkdir(parents=True)
        for name, value in LISTING_TEXTS.items():
            (self.language / name).write_text(value + "\n")
        (self.fastlane / "metadata" / "primary_category.txt").write_text("HEALTH_AND_FITNESS\n")
        (self.fastlane / "metadata" / "secondary_category.txt").write_text("WEATHER\n")
        (self.fastlane / "metadata" / "copyright.txt").write_text("2026 Tester\n")
        (self.fastlane / "age_rating.json").write_text(json.dumps({"healthOrWellnessTopics": True, "violenceRealistic": "NONE"}))
        (self.fastlane / "app_privacy_details.json").write_text(json.dumps(PRIVACY))
        self.screenshots = self.fastlane / "screenshots" / "en-US"
        self.screenshots.mkdir(parents=True)
        (self.screenshots / "iPhone-1-Home.png").write_bytes(png(1320, 2868))
        (self.screenshots / "iPad-1-Home.png").write_bytes(png(2064, 2752))

    def check(self):
        return subprocess.run(["python3", str(CHECK_LISTING), str(self.fastlane)], capture_output=True, text=True, timeout=60)


class CheckListingTests(unittest.TestCase):
    def test_a_complete_listing_prints_nothing_and_passes(self):
        listing = Listing(self)

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr), (0, "", ""))

    def test_each_required_text_missing_is_named(self):
        for name in ["name.txt", "description.txt", "keywords.txt", "support_url.txt", "privacy_url.txt"]:
            with self.subTest(name=name):
                listing = Listing(self)
                (listing.language / name).unlink()
                expected = f"en-US/{name} is missing or empty.\n"

                actual = listing.check()

                self.assertEqual((actual.returncode, actual.stderr), (1, expected))

    def test_an_optional_text_left_out_passes(self):
        for name in ["subtitle.txt", "promotional_text.txt", "marketing_url.txt", "release_notes.txt"]:
            with self.subTest(name=name):
                listing = Listing(self)
                (listing.language / name).unlink(missing_ok=True)

                actual = listing.check()

                self.assertEqual((actual.returncode, actual.stderr), (0, ""))

    def test_a_text_at_its_limit_passes_and_one_character_more_fails(self):
        for name, limit in [("name.txt", 30), ("subtitle.txt", 30), ("promotional_text.txt", 170), ("description.txt", 4000), ("release_notes.txt", 4000)]:
            with self.subTest(name=name):
                listing = Listing(self)
                (listing.language / name).write_text("x" * limit + "\n")
                at_limit = listing.check()
                (listing.language / name).write_text("x" * (limit + 1) + "\n")
                expected = f"en-US/{name} has {limit + 1} characters; App Store Connect takes {limit}.\n"

                actual = listing.check()

                self.assertEqual(at_limit.returncode, 0, at_limit.stderr)
                self.assertEqual((actual.returncode, actual.stderr), (1, expected))

    def test_keywords_are_held_to_one_hundred_bytes_not_characters(self):
        listing = Listing(self)
        (listing.language / "keywords.txt").write_text("\u00e9" * 60 + "\n")
        expected = "en-US/keywords.txt has 120 bytes; App Store Connect takes 100.\n"

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, expected))

    def test_a_one_character_name_fails(self):
        listing = Listing(self)
        (listing.language / "name.txt").write_text("H\n")

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, "en-US/name.txt has 1 character; App Store Connect needs 2.\n"))

    def test_a_url_that_is_not_https_fails(self):
        listing = Listing(self)
        (listing.language / "privacy_url.txt").write_text("http://example.com/privacy\n")

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, "en-US/privacy_url.txt isn't an https URL.\n"))

    def test_an_unknown_or_missing_category_fails(self):
        listing = Listing(self)
        (listing.fastlane / "metadata" / "primary_category.txt").write_text("WELLNESS\n")
        (listing.fastlane / "metadata" / "copyright.txt").unlink()
        expected = "primary_category.txt names WELLNESS, which isn't an App Store category.\ncopyright.txt is missing or empty.\n"

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, expected))

    def test_a_secondary_category_the_same_as_the_primary_fails(self):
        listing = Listing(self)
        (listing.fastlane / "metadata" / "secondary_category.txt").write_text("HEALTH_AND_FITNESS\n")

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, "secondary_category.txt is the same as the primary category.\n"))

    def test_an_age_rating_that_is_not_json_or_has_an_unknown_answer_fails(self):
        listing = Listing(self)
        (listing.fastlane / "age_rating.json").write_text("{")
        broken = listing.check()
        (listing.fastlane / "age_rating.json").write_text(json.dumps({"violenceRealistic": "SOMETIMES"}))

        actual = listing.check()

        self.assertEqual((broken.returncode, broken.stderr), (1, "age_rating.json is missing or isn't JSON.\n"))
        self.assertEqual(actual.returncode, 1)
        self.assertIn("violenceRealistic", actual.stderr)

    def test_privacy_answers_with_an_unknown_type_purpose_or_protection_fail(self):
        for usage, named in [
            ({"category": "MOODS", "purposes": ["ANALYTICS"], "data_protections": ["DATA_NOT_LINKED_TO_YOU"]}, "MOODS"),
            ({"category": "CRASH_DATA", "purposes": ["SELLING"], "data_protections": ["DATA_NOT_LINKED_TO_YOU"]}, "SELLING"),
            ({"category": "CRASH_DATA", "purposes": ["ANALYTICS"], "data_protections": ["ENCRYPTED"]}, "ENCRYPTED"),
            ({"category": "CRASH_DATA", "purposes": [], "data_protections": ["DATA_NOT_LINKED_TO_YOU"]}, "CRASH_DATA"),
        ]:
            with self.subTest(named=named):
                listing = Listing(self)
                (listing.fastlane / "app_privacy_details.json").write_text(json.dumps([usage]))

                actual = listing.check()

                self.assertEqual(actual.returncode, 1)
                self.assertEqual(len(actual.stderr.splitlines()), 1)
                self.assertIn(named, actual.stderr)

    def test_data_not_collected_needs_no_type_or_purpose(self):
        listing = Listing(self)
        (listing.fastlane / "app_privacy_details.json").write_text(json.dumps([{"data_protections": ["DATA_NOT_COLLECTED"]}]))

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (0, ""))

    def test_every_size_app_store_connect_takes_passes_upright_or_sideways(self):
        for width, height in [(1320, 2868), (1290, 2796), (1260, 2736), (2868, 1320), (2064, 2752), (2048, 2732), (2752, 2064)]:
            with self.subTest(size=(width, height)):
                listing = Listing(self)
                (listing.screenshots / "extra.png").write_bytes(png(width, height))

                actual = listing.check()

                self.assertEqual((actual.returncode, actual.stderr), (0, ""))

    def test_a_screenshot_of_another_size_or_not_a_png_fails(self):
        listing = Listing(self)
        (listing.screenshots / "small.png").write_bytes(png(1179, 2556))
        (listing.screenshots / "photo.jpg").write_bytes(b"\xff\xd8\xff")
        expected = "screenshots/en-US/photo.jpg isn't a PNG.\nscreenshots/en-US/small.png is 1179 x 2556, a size App Store Connect doesn't take.\n"

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, expected))

    def test_a_display_without_a_screenshot_names_just_app_store_screenshots(self):
        listing = Listing(self)
        (listing.screenshots / "iPad-1-Home.png").unlink()
        expected = "No 13-inch iPad screenshot in screenshots/en-US: run just app-store-screenshots.\n"

        actual = listing.check()

        self.assertEqual((actual.returncode, actual.stderr), (1, expected))

    def test_ten_screenshots_of_a_display_pass_and_eleven_fail(self):
        listing = Listing(self)
        for number in range(2, 11):
            (listing.screenshots / f"iPhone-{number}.png").write_bytes(png(1320, 2868))
        ten = listing.check()
        (listing.screenshots / "iPhone-11.png").write_bytes(png(1320, 2868))
        expected = "11 6.9-inch iPhone screenshots in screenshots/en-US; App Store Connect takes 10.\n"

        actual = listing.check()

        self.assertEqual(ten.returncode, 0, ten.stderr)
        self.assertEqual((actual.returncode, actual.stderr), (1, expected))


class AppStoreMetadataTests(unittest.TestCase):
    """`just app-store-metadata`'s script, with a stand-in `bundle` that records how it was called."""

    def stand_ins(self):
        stand_ins = StandIns(self)
        path = stand_ins.work / "bin" / "bundle"
        path.write_text(STAND_IN_BUNDLE.format(work=stand_ins.work))
        path.chmod(path.stat().st_mode | stat.S_IXUSR)
        return stand_ins

    def bundle_calls(self, stand_ins):
        calls = stand_ins.work / "bundle-calls"
        return calls.read_text().splitlines() if calls.exists() else []

    def test_with_no_key_it_names_just_asc_key_in_one_line_and_never_runs_fastlane(self):
        stand_ins = self.stand_ins()
        listing = Listing(self)
        for field in CONTACT:
            stand_ins.store(f"headfront-beta-contact-{field}")
        expected = "No App Store Connect API key in the Keychain (headfront-asc-key-id is missing, and HEADFRONT_ASC_KEY_ID isn't set): run just asc-key first.\n"

        actual = run([APP_STORE_METADATA, listing.root], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout, actual.stderr), (1, "", expected))
        self.assertEqual(self.bundle_calls(stand_ins), [])

    def test_a_listing_that_fails_its_check_never_runs_fastlane(self):
        stand_ins = self.stand_ins()
        listing = Listing(self)
        (listing.language / "description.txt").unlink()

        actual = run([APP_STORE_METADATA, listing.root], stand_ins.environment(**ENVIRONMENT))

        self.assertEqual((actual.returncode, actual.stderr), (1, "en-US/description.txt is missing or empty.\n"))
        self.assertEqual(self.bundle_calls(stand_ins), [])

    def test_with_the_credentials_and_a_listing_that_passes_it_runs_the_app_store_metadata_lane(self):
        stand_ins = self.stand_ins()
        listing = Listing(self)
        expected = ["check", "exec fastlane app_store_metadata"]

        actual = run([APP_STORE_METADATA, listing.root], stand_ins.environment(**ENVIRONMENT))

        self.assertEqual(actual.returncode, 0, actual.stderr)
        self.assertEqual(self.bundle_calls(stand_ins), expected)


if __name__ == "__main__":
    unittest.main()
