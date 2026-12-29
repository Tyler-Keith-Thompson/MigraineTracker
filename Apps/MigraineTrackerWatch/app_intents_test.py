"""The intents, phrases and App Shortcuts in the built watch app's Metadata.appintents.

Siri and Shortcuts on the watch know the app's intents only from that directory, which the build reads
out of Sources/WatchSiriIntents (`app_intents` in BUILD.bazel) and which nothing in the app reads.
Without it, or with an intent left out, the app builds, runs and passes every other test, and Siri says
it can't help. So this reads the metadata out of the built app and pins the intents, whether each runs
on a locked watch, that none opens the app, the kinds of pain it knows before the app was ever opened,
and every phrase. The metadata is read apart from the app's code, so this also checks that the binary holds
each intent it names.
"""

import glob
import json
import unittest
import zipfile

METADATA = "Metadata.appintents/extract.actionsdata"

# LNActionMetadata's numbers for IntentAuthenticationPolicy.
ALWAYS_ALLOWED = 0
REQUIRES_AUTHENTICATION = 1
# IntentModes.background.
BACKGROUND = 1

POLICIES = {
    "LogMainPainIntent": REQUIRES_AUTHENTICATION,
    "LogPainIntent": REQUIRES_AUTHENTICATION,
    "PressureIntent": ALWAYS_ALLOWED,
    "RiskIntent": REQUIRES_AUTHENTICATION,
}

# The Smart Stack's log button runs it, and Siri and Shortcuts, which have LogPainIntent, don't offer it.
WIDGET_INTENT = "LogMainPainIntent"
# IntentExecutionTargets.main: without it the system runs the button's intent in the widget extension, which
# can't open the watch's log, and the tap logs nothing.
APP_PROCESS_ALONE = [{"type": 1}]

# Every App Shortcut in the order the app lists them: its intent, and its phrases.
SHORTCUTS = [
    ("LogPainIntent", [
        "Log a ${kind} in ${applicationName}",
        "Log ${kind} in ${applicationName}",
        "Log my ${kind} in ${applicationName}",
        "I have a ${kind} in ${applicationName}",
        "I have ${kind} in ${applicationName}",
        "Log pain in ${applicationName}",
        "Log my pain in ${applicationName}",
    ]),
    ("RiskIntent", [
        "What's my migraine risk in ${applicationName}",
        "What is my migraine risk in ${applicationName}",
        "What's my risk in ${applicationName}",
        "What is my risk in ${applicationName}",
    ]),
    ("PressureIntent", [
        "What's the pressure in ${applicationName}",
        "What is the pressure in ${applicationName}",
        "What's the air pressure in ${applicationName}",
        "What is the air pressure in ${applicationName}",
    ]),
]


def archive():
    archives = glob.glob("Apps/MigraineTrackerWatch/MigraineTrackerWatch.zip")
    if len(archives) != 1:
        raise AssertionError(f"expected the watch app's archive in the runfiles, found {archives}")
    return zipfile.ZipFile(archives[0])


class AppIntentsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with archive() as app:
            root = next(name for name in app.namelist() if name.endswith(".app/" + METADATA))[:-len(METADATA)]
            cls.metadata = json.loads(app.read(root + METADATA))
            cls.binary = app.read(root + "MigraineTrackerWatch")

    def test_each_intent_is_there_with_its_lock_policy_and_none_opens_the_app(self):
        actions = self.metadata["actions"]
        self.assertEqual({name: action["authenticationPolicy"] for name, action in actions.items()}, POLICIES)
        for name, action in actions.items():
            with self.subTest(intent=name):
                self.assertTrue(action["isAuthPolExplicit"])
                self.assertEqual(action["supportedModes"], BACKGROUND)
                self.assertFalse(action["openAppWhenRun"])
                self.assertEqual(action["isDiscoverable"], name != WIDGET_INTENT)

    def test_the_smart_stacks_button_runs_in_the_app(self):
        self.assertEqual(self.metadata["actions"][WIDGET_INTENT]["allowedTargets"], APP_PROCESS_ALONE)

    def test_no_intent_needs_a_value(self):
        required = [
            (name, parameter["name"])
            for name, action in sorted(self.metadata["actions"].items())
            for parameter in action["parameters"]
            if not parameter["isOptional"]
        ]
        self.assertEqual(required, [])

    def test_every_phrase_is_there(self):
        shortcuts = [
            (shortcut["actionIdentifier"], [phrase["key"] for phrase in shortcut["phraseTemplates"]])
            for shortcut in self.metadata["autoShortcuts"]
        ]
        self.assertEqual(shortcuts, SHORTCUTS)

    def test_the_kinds_the_app_names_are_known_before_it_is_opened(self):
        kinds = {
            enum["identifier"]: [case["displayRepresentation"]["title"]["key"] for case in enum["cases"]]
            for enum in self.metadata["enums"]
        }
        self.assertEqual(kinds, {"FixedPainKind": ["Migraine", "Headache", "Joint pain", "Back pain"]})

    # The type's name in Swift's metadata, which the system finds an intent's code by.
    def test_each_intents_code_is_in_the_binary(self):
        for name, action in self.metadata["actions"].items():
            with self.subTest(intent=name):
                self.assertIn(action["mangledTypeName"].encode(), self.binary)


if __name__ == "__main__":
    unittest.main()
