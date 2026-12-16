"""The app's Info.plist carries what Core Location needs before it will ask for the location.

Without NSLocationWhenInUseUsageDescription, Core Location never shows the prompt, and the app
quietly goes without a location. Nothing else fails, so this test does.
"""

import plistlib
import unittest

INFO_PLIST = "Apps/MigraineTracker/Info.plist"


class InfoPlistTest(unittest.TestCase):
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
