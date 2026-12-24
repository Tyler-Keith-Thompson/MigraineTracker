"""Tests of `just testflight`'s scripts against a stand-in `security` and `date` and scratch git
repositories. No Keychain, App Store Connect or real clock is involved.

The stand-in `security` answers `find-generic-password -w -s <service> -a <account>` with the
contents of `<work>/keychain/<service>` when the account is the one in `<work>/keychain-account`, as
security prints a password asked for with -w, and fails as security does otherwise. The stand-in
`date` prints `<work>/now` when asked for the UTC time as YYYYMMDDHHMM.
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
        for name, body in [("security", STAND_IN_SECURITY), ("date", STAND_IN_DATE)]:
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


if __name__ == "__main__":
    unittest.main()
