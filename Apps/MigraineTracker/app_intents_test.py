"""The intents, phrases and App Shortcuts in the built app's Metadata.appintents.

Siri, Shortcuts, Spotlight and the Action button know the app's intents only from that directory,
which the build reads out of Sources/SiriIntents (`app_intents` in BUILD.bazel) and which nothing
in the app reads. Without it, or with an intent left out, the app builds, runs and passes every other
test, and Siri says it can't help. So this reads the metadata out of the built .ipa and pins the
intents, whether each runs on a locked phone, that none opens the app, the kinds of pain it knows
before the app was ever opened, and every phrase.
"""

import glob
import json
import unittest
import zipfile

METADATA = "Payload/MigraineTracker.app/Metadata.appintents/"

# LNActionMetadata's numbers for IntentAuthenticationPolicy.
ALWAYS_ALLOWED = 0
REQUIRES_AUTHENTICATION = 1
# IntentModes.background.
BACKGROUND = 1

POLICIES = {
    "LogPainIntent": ALWAYS_ALLOWED,
    "LogEarlierPainIntent": ALWAYS_ALLOWED,
    "PressureIntent": ALWAYS_ALLOWED,
    "RiskIntent": REQUIRES_AUTHENTICATION,
}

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
    ("LogPainIntent", [
        "Log ${named} in ${applicationName}",
        "Log my ${named} in ${applicationName}",
        "I have ${named} in ${applicationName}",
    ]),
    ("LogEarlierPainIntent", [
        "Log an earlier ${kind} in ${applicationName}",
        "Log earlier ${kind} in ${applicationName}",
        "Log earlier pain in ${applicationName}",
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
    archives = glob.glob("Apps/MigraineTracker/MigraineTracker.ipa")
    if len(archives) != 1:
        raise AssertionError(f"expected the app's .ipa in the runfiles, found {archives}")
    return zipfile.ZipFile(archives[0])


class AppIntentsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with archive() as app:
            cls.names = app.namelist()
            cls.metadata = json.loads(app.read(METADATA + "extract.actionsdata"))

    def test_each_intent_is_there_with_its_lock_policy_and_none_opens_the_app(self):
        actions = self.metadata["actions"]
        self.assertEqual({name: action["authenticationPolicy"] for name, action in actions.items()}, POLICIES)
        for name, action in actions.items():
            with self.subTest(intent=name):
                self.assertTrue(action["isAuthPolExplicit"])
                self.assertEqual(action["supportedModes"], BACKGROUND)
                self.assertFalse(action["openAppWhenRun"])
                self.assertTrue(action["isDiscoverable"])

    def test_only_the_earlier_start_must_be_given(self):
        required = [
            (name, parameter["name"])
            for name, action in sorted(self.metadata["actions"].items())
            for parameter in action["parameters"]
            if not parameter["isOptional"]
        ]
        self.assertEqual(required, [("LogEarlierPainIntent", "start")])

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

    def test_the_kinds_the_person_named_come_from_a_query(self):
        self.assertEqual(self.metadata["entities"]["NamedPain"]["defaultQueryIdentifier"], "SiriIntents.NamedPainQuery")

    # Lets Siri take phrases near the ones above (`app_intents_flexible_matching`, on by default).
    def test_the_language_model_of_the_phrases_is_there(self):
        self.assertIn(METADATA + "nlu/nlu.lzfse", self.names)


if __name__ == "__main__":
    unittest.main()
