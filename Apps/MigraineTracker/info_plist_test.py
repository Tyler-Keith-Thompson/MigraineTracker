"""The app's Info.plist: the name on the home screen, and what Core Location needs before it asks.

Without NSLocationWhenInUseUsageDescription, Core Location never shows the prompt, and the app
quietly goes without a location. Nothing else fails, so this test does.
"""

import plistlib
import unittest

INFO_PLIST = "Apps/MigraineTracker/Info.plist"


class InfoPlistTest(unittest.TestCase):
    def test_the_home_screen_shows_the_app_as_headfront(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = info.get("CFBundleDisplayName")

        self.assertEqual(actual, "Headfront")

    def test_the_permission_reasons_name_the_app_as_the_person_sees_it(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = sorted(key for key, value in info.items() if key.endswith("UsageDescription") and "MigraineTracker" in value)

        self.assertEqual(actual, [])

    def test_the_when_in_use_location_reason_is_there_and_not_blank(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = info.get("NSLocationWhenInUseUsageDescription")

        self.assertIsInstance(actual, str)
        self.assertNotEqual(actual.strip(), "")

    def test_the_app_never_asks_for_the_location_in_the_background(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = sorted(key for key in info if key.startswith("NSLocationAlways"))

        self.assertEqual(actual, [])


if __name__ == "__main__":
    unittest.main()
