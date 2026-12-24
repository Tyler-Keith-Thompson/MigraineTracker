"""Tests of `just testflight`'s scripts against a stand-in `security` and `date` and scratch git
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

    def commit(self, subject):
        self.git("commit", "--allow-empty", "-q", "-m", subject)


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
    def test_it_lists_the_commits_since_the_last_upload_newest_first_each_cut_after_its_first_sentence(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-1: shipped before. More.")
        stand_ins.git("tag", "testflight/202612220900")
        stand_ins.commit("[main] - MT-2: the history scrolls. It also does more, at length.")
        stand_ins.commit("[main] - MT-3: version 0.1.2 reads the barometer")
        expected = "- MT-3: version 0.1.2 reads the barometer\n- MT-2: the history scrolls.\n"

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual((actual.returncode, actual.stdout), (0, expected), actual.stderr)

    def test_before_the_first_upload_it_lists_the_last_twenty_commits(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        for number in range(1, 26):
            stand_ins.commit(f"[main] - MT-{number}: change {number}.")

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment()).stdout.splitlines()

        self.assertEqual((len(actual), actual[0], actual[-1]), (20, "- MT-25: change 25.", "- MT-6: change 6."))

    def test_it_is_held_to_four_thousand_characters_by_leaving_out_the_oldest_lines(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        for number in range(1, 21):
            stand_ins.commit(f"[main] - MT-{number}: " + "x" * 290 + ".")

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment()).stdout.rstrip("\n")

        self.assertLessEqual(len(actual), 4000)
        self.assertEqual(len(actual.splitlines()), 13)
        self.assertTrue(actual.startswith("- MT-20: "))

    def test_a_first_line_longer_than_the_limit_is_cut_short(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-1: " + "y" * 5000)

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment()).stdout.rstrip("\n")

        self.assertEqual((len(actual), actual[-1]), (4000, "\u2026"))

    def test_with_nothing_since_the_last_upload_it_says_fixes_and_improvements(self):
        stand_ins = StandIns(self)
        stand_ins.git("init", "-q")
        stand_ins.commit("[main] - MT-1: shipped.")
        stand_ins.git("tag", "testflight/202612220900")

        actual = run([CHANGELOG, stand_ins.repository], stand_ins.environment())

        self.assertEqual(actual.stdout, "- Fixes and improvements.\n")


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


if __name__ == "__main__":
    unittest.main()
