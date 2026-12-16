"""The app's Info.plist: the name on the home screen, what Core Location needs before it asks, and
the TLS the app's network traffic must use.

Without NSLocationWhenInUseUsageDescription, Core Location never shows the prompt, and the app
quietly goes without a location. Nothing else fails, so this test does.

App Transport Security has no key that raises the minimum TLS version for every host: its default
is TLS 1.2, and only an exception domain can ask for more. So every host the app talks to is an
exception domain that asks for TLS 1.3 (Open-Meteo, D3, and its subdomains: api., archive-api.,
...), arbitrary loads stay off for everything else, and these tests pin both. TLS 1.3 is what
carries the hybrid key exchange: on iOS 26 URLSession offers X25519MLKEM768 (ML-KEM-768 with
X25519) in every TLS 1.3 handshake by default, so no code asks for it, and no network client
exists yet to hold any. The server picks the group, though, and ATS can't require one: checked on
2026-12-16 with OpenSSL 4.1.1, api.open-meteo.com negotiates TLS 1.3 with X25519 alone and refuses
a handshake that offers only X25519MLKEM768, so its traffic is classical until it adds the hybrid.
A new host gets an entry here before the app reaches it.
"""

# The hosts the app reaches, each with its subdomains.
HOSTS = ["open-meteo.com"]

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


if __name__ == "__main__":
    unittest.main()
