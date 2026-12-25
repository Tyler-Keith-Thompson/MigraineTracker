"""The app's Info.plist: the name on the home screen, what Core Location, HealthKit and EventKit need
before they ask, the TLS the app's network traffic must use, the background refresh the weather
fill runs from, and the pushes that tell the sync another device changed something.

HealthKit ends the app the moment it asks for access without both NSHealthShareUsageDescription and
NSHealthUpdateUsageDescription, and refuses every call without the HealthKit entitlement, so the
entitlements file is checked beside the Info.plist. The app asks for headaches alone, never clinical
health records, so it carries no com.apple.developer.healthkit.access.

CloudKit traps the moment the app makes a container its entitlements don't name, so the iCloud
container the key sharing and the sync reach is pinned beside HealthKit; the app asks for CloudKit alone
of iCloud's services, and the development push environment, which CloudKit's sync engine needs to
hear of another device's changes.

Without NSLocationWhenInUseUsageDescription, Core Location never shows the prompt, and the app
quietly goes without a location. Nothing else fails, so this test does.

EventKit ends the app the moment it asks for full access to events without
NSCalendarsFullAccessUsageDescription, which is the least access that can read them (write-only
access can't); the app never asks to write, so it carries no NSCalendarsWriteOnlyAccessUsageDescription.

App Transport Security has no key that raises the minimum TLS version for every host: its default
is TLS 1.2, and only an exception domain can ask for more. So every host the app talks to is an
exception domain that asks for TLS 1.3 (Open-Meteo, D3, and its subdomains: api., archive-api.,
air-quality-api., ...), arbitrary loads stay off for everything else, and these tests pin both.
TLS 1.3 is what carries the hybrid key exchange: on iOS 26 URLSession offers X25519MLKEM768
(ML-KEM-768 with X25519) in every TLS 1.3 handshake by default, so no code asks for it; the weather
history's and the air quality history's URLSessions also set TLS 1.3 as their own minimum. The
server picks the group, though, and ATS can't require one: checked on
2026-12-16 with OpenSSL 4.1.1, api.open-meteo.com negotiates TLS 1.3 with X25519 alone and refuses
a handshake that offers only X25519MLKEM768, so its traffic is classical until it adds the hybrid.
A new host gets an entry here before the app reaches it.

The app runs on the iPad too, which offers Split View and Slide Over only to an app that turns to every
orientation there and has a launch screen; App Store validation refuses an iPad app that lists fewer
without asking for the full screen.

App Store Connect asks each build whether it uses encryption that export rules don't exempt; the app
answers in its Info.plist (ITSAppUsesNonExemptEncryption, false: CryptoKit's standard algorithms,
used only to protect the person's own data), so no upload waits on the question. The version and
build number come from Apps/MigraineTracker's apple_bundle_version alone, for the app, the watch app
and the widget, so no Info.plist names them. The App Store build (`just testflight`) takes
Distribution.entitlements: the device's, with production pushes, CloudKit's production environment
and beta-reports-active, which TestFlight's App Store profiles grant. The privacy manifest says why
the app reads the APIs App Store Connect asks a reason for.

The simulator's build takes Simulator.entitlements instead: the same entitlements, and the
application identifier and Keychain group the simulator's Keychain refuses an app without, named
with `SIMULATOR.` and the bundle identifier, as no provisioning profile gives the simulator a team.
"""

# The hosts the app reaches, each with its subdomains.
HOSTS = ["open-meteo.com"]

# The hosts the weather history asks (Sources/WeatherHistory/WeatherHistoryEndpoint.swift) and the air
# quality history asks (Sources/AirQualityHistory/AirQualityHistoryService.swift): each must fall
# under one of HOSTS.
ENDPOINT_HOSTS = ["api.open-meteo.com", "archive-api.open-meteo.com", "air-quality-api.open-meteo.com"]

# The iCloud container the person's devices share the data key through, which
# Sources/KeySharing/_KeySharingDatabase.swift names: "iCloud." and the app's bundle identifier.
ICLOUD_CONTAINER = "iCloud.io.github.tyler-keith-thompson.migrainetracker"

# The app's bundle identifier (Apps/MigraineTracker/BUILD.bazel), which the simulator's application
# identifier and Keychain group name after `SIMULATOR.`.
BUNDLE_ID = "io.github.tyler-keith-thompson.migrainetracker"

# The background refresh task the weather fill registers: the app's bundle identifier and
# ".weatherfill". BGTaskScheduler refuses to register one not listed, so the app's constant is read
# from its source too and must match.
WEATHER_FILL_TASK = "io.github.tyler-keith-thompson.migrainetracker.weatherfill"

import json
import plistlib
import re
import unittest

INFO_PLIST = "Apps/MigraineTracker/Info.plist"
ENTITLEMENTS = "Apps/MigraineTracker/MigraineTracker.entitlements"
SIMULATOR_ENTITLEMENTS = "Apps/MigraineTracker/Simulator.entitlements"
APP_SOURCE = "Apps/MigraineTracker/MigraineTrackerApp.swift"
DISTRIBUTION_ENTITLEMENTS = "Apps/MigraineTracker/Distribution.entitlements"
PRIVACY_MANIFEST = "Apps/MigraineTracker/Resources/PrivacyInfo.xcprivacy"
WATCH_BUNDLES = ["Apps/MigraineTrackerWatch", "Apps/MigraineTrackerWatchWidget"]
SURFACE_COLOR_SET = "Apps/MigraineTracker/Resources/Assets.xcassets/Surface.colorset/Contents.json"

# DesignSystem's surface (Sources/DesignSystem/Colors.swift), light and dark, as "#RRGGBB".
SURFACE = {"light": "#F6F7F9", "dark": "#0F1622"}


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

    # The app runs on the iPhone and the iPad, and one Info.plist serves both, so no reason names
    # the device. The motion one may still speak of "the device's barometer": Core Motion shows that
    # prompt only once the barometer starts, which BarometerService does only on a device that has
    # one (readings() ends unavailable first where isRelativeAltitudeAvailable is false), and the
    # onboarding skips the motion page there while Home never starts the barometer. It can't name
    # the iPhone, though: many iPads have a barometer, and ask too.
    def test_no_permission_reason_names_the_iphone_or_the_ipad(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = sorted(key for key, value in info.items() if key.endswith("UsageDescription") and ("iPhone" in value or "iPad" in value))

        self.assertEqual(actual, [])

    def test_the_when_in_use_location_reason_is_there_and_not_blank(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = info.get("NSLocationWhenInUseUsageDescription")

        self.assertIsInstance(actual, str)
        self.assertNotEqual(actual.strip(), "")

    # The watch app starts the watch's barometer as it opens, and Core Motion ends an app that asks for
    # motion data without a reason in its own Info.plist; the watch simulator has no barometer, so
    # nothing else shows it.
    def test_the_iphone_app_and_the_watch_app_each_give_a_motion_reason(self):
        def reason(path):
            with open(path, "rb") as file:
                return plistlib.load(file).get("NSMotionUsageDescription", "")

        plists = [INFO_PLIST, "Apps/MigraineTrackerWatch/Info.plist"]

        actual = {path: reason(path).strip() != "" for path in plists}

        self.assertEqual(actual, {path: True for path in plists})

    def test_the_calendar_reason_for_reading_is_there_and_not_blank(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = info.get("NSCalendarsFullAccessUsageDescription")

        self.assertIsInstance(actual, str)
        self.assertNotEqual(actual.strip(), "")

    def test_the_app_never_asks_to_write_to_the_calendar(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = sorted(key for key in info if key.startswith("NSCalendars") and key != "NSCalendarsFullAccessUsageDescription")

        self.assertEqual(actual, [])

    def test_the_health_reasons_for_writing_and_reading_are_there_and_not_blank(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = {key: isinstance(info.get(key), str) and info[key].strip() != "" for key in ("NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription")}

        self.assertEqual(actual, {"NSHealthShareUsageDescription": True, "NSHealthUpdateUsageDescription": True})

    def test_the_app_is_entitled_to_healthkit_cloudkit_in_its_own_container_and_pushes_and_nothing_more(self):
        with open(ENTITLEMENTS, "rb") as file:
            entitlements = plistlib.load(file)

        actual = entitlements

        self.assertEqual(actual, {
            "aps-environment": "development",
            "com.apple.developer.healthkit": True,
            "com.apple.developer.icloud-container-identifiers": [ICLOUD_CONTAINER],
            "com.apple.developer.icloud-services": ["CloudKit"],
        })

    def test_the_simulator_build_is_entitled_as_a_device_is_and_names_its_application_and_keychain_group(self):
        with open(ENTITLEMENTS, "rb") as file:
            device = plistlib.load(file)
        with open(SIMULATOR_ENTITLEMENTS, "rb") as file:
            simulator = plistlib.load(file)
        expected = {
            **device,
            "application-identifier": f"SIMULATOR.{BUNDLE_ID}",
            "keychain-access-groups": [f"SIMULATOR.{BUNDLE_ID}"],
        }

        actual = simulator

        self.assertEqual(actual, expected)

    def test_the_app_says_it_uses_no_encryption_export_rules_do_not_exempt(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = info.get("ITSAppUsesNonExemptEncryption")

        self.assertIs(actual, False)

    def test_no_bundle_sets_its_own_version_or_build_number(self):
        plists = [INFO_PLIST] + [f"{bundle}/Info.plist" for bundle in WATCH_BUNDLES]

        def versions(path):
            with open(path, "rb") as file:
                info = plistlib.load(file)
            return sorted(key for key in info if key in ("CFBundleVersion", "CFBundleShortVersionString"))

        actual = {path: versions(path) for path in plists}

        self.assertEqual(actual, {path: [] for path in plists})

    def test_the_app_store_build_is_entitled_as_a_device_is_with_production_pushes_and_cloudkit_and_beta_reports(self):
        with open(ENTITLEMENTS, "rb") as file:
            device = plistlib.load(file)
        with open(DISTRIBUTION_ENTITLEMENTS, "rb") as file:
            distribution = plistlib.load(file)
        expected = {
            **device,
            "aps-environment": "production",
            "beta-reports-active": True,
            "com.apple.developer.icloud-container-environment": "Production",
        }

        actual = distribution

        self.assertEqual(actual, expected)

    def test_the_watch_app_and_widget_app_store_builds_are_entitled_as_their_device_builds_with_beta_reports(self):
        def entitlements(path):
            with open(path, "rb") as file:
                return plistlib.load(file)

        expected = {bundle: {**entitlements(f"{bundle}/Device.entitlements"), "beta-reports-active": True} for bundle in WATCH_BUNDLES}

        actual = {bundle: entitlements(f"{bundle}/Distribution.entitlements") for bundle in WATCH_BUNDLES}

        self.assertEqual(actual, expected)

    def test_the_privacy_manifest_gives_reasons_for_user_defaults_and_the_time_since_boot_and_tracks_nothing(self):
        with open(PRIVACY_MANIFEST, "rb") as file:
            manifest = plistlib.load(file)

        actual = (
            manifest.get("NSPrivacyTracking"),
            manifest.get("NSPrivacyTrackingDomains"),
            {entry["NSPrivacyAccessedAPIType"]: entry["NSPrivacyAccessedAPITypeReasons"] for entry in manifest.get("NSPrivacyAccessedAPITypes", [])},
            sorted((entry["NSPrivacyCollectedDataType"], entry["NSPrivacyCollectedDataTypeLinked"], entry["NSPrivacyCollectedDataTypeTracking"]) for entry in manifest.get("NSPrivacyCollectedDataTypes", [])),
        )

        self.assertEqual(actual, (
            False,
            [],
            {
                "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"],
                "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"],
            },
            [
                ("NSPrivacyCollectedDataTypeCrashData", False, False),
                ("NSPrivacyCollectedDataTypeOtherDiagnosticData", False, False),
                ("NSPrivacyCollectedDataTypePerformanceData", False, False),
                ("NSPrivacyCollectedDataTypeProductInteraction", False, False),
            ],
        ))

    def test_the_app_never_asks_for_the_location_in_the_background(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = sorted(key for key in info if key.startswith("NSLocationAlways"))

        self.assertEqual(actual, [])

    def test_arbitrary_loads_stay_off_everywhere(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        transport = info.get("NSAppTransportSecurity", {})

        loosening = [key for key in transport if key.startswith("NSAllowsArbitraryLoads") or key == "NSAllowsLocalNetworking"]

        actual = sorted(key for key in loosening if transport[key] is not False)

        self.assertEqual(actual, [])

    def test_every_host_the_app_reaches_requires_tls_1_3_with_its_subdomains(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        domains = info.get("NSAppTransportSecurity", {}).get("NSExceptionDomains", {})

        actual = {host: (domains.get(host, {}).get("NSExceptionMinimumTLSVersion"), domains.get(host, {}).get("NSIncludesSubdomains")) for host in HOSTS}

        self.assertEqual(actual, {host: ("TLSv1.3", True) for host in HOSTS})

    def test_no_exception_domain_lowers_what_app_transport_security_requires(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        domains = info.get("NSAppTransportSecurity", {}).get("NSExceptionDomains", {})

        actual = sorted(
            f"{host}: {key}"
            for host, settings in domains.items()
            for key, value in settings.items()
            if (key == "NSExceptionMinimumTLSVersion" and value != "TLSv1.3")
            or (key in ("NSExceptionAllowsInsecureHTTPLoads", "NSThirdPartyExceptionAllowsInsecureHTTPLoads") and value is not False)
            or (key in ("NSExceptionRequiresForwardSecrecy", "NSThirdPartyExceptionRequiresForwardSecrecy") and value is not True)
            or key == "NSThirdPartyExceptionMinimumTLSVersion"
        )

        self.assertEqual(actual, [])

    def test_every_exception_domain_is_a_host_the_app_reaches(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        domains = info.get("NSAppTransportSecurity", {}).get("NSExceptionDomains", {})

        actual = sorted(domains)

        self.assertEqual(actual, sorted(HOSTS))


    def test_every_host_the_weather_and_air_quality_histories_ask_is_under_an_exception_domain_with_its_subdomains(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        domains = info.get("NSAppTransportSecurity", {}).get("NSExceptionDomains", {})

        def covered(host):
            return any(
                host == domain or (host.endswith("." + domain) and settings.get("NSIncludesSubdomains") is True)
                for domain, settings in domains.items()
            )

        actual = {host: covered(host) for host in ENDPOINT_HOSTS}

        self.assertEqual(actual, {host: True for host in ENDPOINT_HOSTS})

    def test_the_weather_fill_may_run_as_a_background_refresh_and_the_sync_takes_pushes(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = (info.get("UIBackgroundModes"), info.get("BGTaskSchedulerPermittedIdentifiers"))

        self.assertEqual(actual, (["fetch", "remote-notification"], [WEATHER_FILL_TASK]))

    def test_the_app_registers_the_background_refresh_the_info_plist_permits(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        with open(APP_SOURCE) as file:
            source = file.read()

        actual = re.findall(r'static let weatherFillTask = "([^"]*)"', source)

        self.assertEqual(actual, info.get("BGTaskSchedulerPermittedIdentifiers"))

    def test_on_the_ipad_the_app_turns_to_every_orientation_and_has_a_launch_screen(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)

        actual = (
            sorted(info.get("UISupportedInterfaceOrientations~ipad", [])),
            "UILaunchScreen" in info,
            info.get("UIRequiresFullScreen", False),
        )

        self.assertEqual(actual, (sorted([
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight",
            "UIInterfaceOrientationPortrait",
            "UIInterfaceOrientationPortraitUpsideDown",
        ]), True, False))

    def test_the_launch_screen_is_the_surface_the_screens_are_drawn_on_in_light_and_dark_mode(self):
        with open(INFO_PLIST, "rb") as file:
            info = plistlib.load(file)
        with open(SURFACE_COLOR_SET) as file:
            colors = json.load(file)["colors"]

        def hex_of(entry):
            components = entry["color"]["components"]
            return "#" + "".join(f"{int(components[channel], 16):02X}" for channel in ("red", "green", "blue"))

        def appearance(entry):
            return next((item["value"] for item in entry.get("appearances", []) if item["appearance"] == "luminosity"), "light")

        actual = (
            info.get("UILaunchScreen", {}).get("UIColorName"),
            {appearance(entry): hex_of(entry) for entry in colors},
        )

        self.assertEqual(actual, ("Surface", SURFACE))


if __name__ == "__main__":
    unittest.main()
