"""The app's executable holds the debug-only modules in a debug build and none of them optimized.

The sample data (Sources/SampleData), the drawer's Sample Data entries (Sources/SampleDataDrawer),
the drawer's usage analytics destination (Sources/UsageAnalyticsDrawer), its Medication events
entry (Sources/MedicationEventsDrawer) and its Send a test crash report entry
(Sources/CrashReportingDrawer) are linked into debug builds alone: BUILD.bazel adds
SampleDataDrawer, UsageAnalyticsDrawer, MedicationEventsDrawer and CrashReportingDrawer to the app's
dependencies
except under --compilation_mode=opt, and MigraineTrackerApp.swift imports and installs them under
`#if DEBUG`. This reads the executable out of the built .ipa and looks for the modules' names, which
Swift writes into every symbol it mangles from them and into each module's own metadata, so a
release binary that linked any of their code would hold them even stripped of its symbol table.

Run with --absent (an optimized build: no name may appear) or --present (a debug build: each
must, which shows the search finds what it looks for). BUILD.bazel picks the flag by compilation
mode, so `just test-release` checks the release binary and `just test` the debug one.
"""

import glob
import sys
import unittest
import zipfile

# The modules a release binary must not hold, each as Swift mangles a module's name: its length,
# then the name.
MODULES = ["SampleData", "SampleDataDrawer", "UsageAnalyticsDrawer", "MedicationEventsDrawer", "CrashReportingDrawer"]

# The app's bundle and executable inside the .ipa.
EXECUTABLE = "Payload/MigraineTracker.app/MigraineTracker"


def mangled(module):
    return f"{len(module)}{module}".encode()


def executable():
    archives = glob.glob("Apps/MigraineTracker/MigraineTracker.ipa")
    if len(archives) != 1:
        raise AssertionError(f"expected the app's .ipa in the runfiles, found {archives}")
    with zipfile.ZipFile(archives[0]) as archive:
        return archive.read(EXECUTABLE)


class ReleaseBinaryTest(unittest.TestCase):
    expect_present = False

    def test_the_debug_only_modules_are_linked_only_into_a_debug_build(self):
        binary = executable()
        for module in MODULES:
            with self.subTest(module=module):
                found = mangled(module) in binary
                self.assertEqual(
                    found,
                    self.expect_present,
                    f"{module} {'missing from the debug' if self.expect_present else 'linked into the release'} binary",
                )


if __name__ == "__main__":
    mode = sys.argv.pop(1) if len(sys.argv) > 1 else ""
    if mode not in ("--absent", "--present"):
        sys.exit("pass --absent (an optimized build) or --present (a debug build)")
    ReleaseBinaryTest.expect_present = mode == "--present"
    unittest.main()
