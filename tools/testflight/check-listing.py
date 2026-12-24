"""Checks the App Store listing kept under fastlane/ before `just app-store-metadata` uploads it, and
uploads nothing: every field App Store Connect requires is there, each text is within its limit, the
categories are ones App Store Connect knows, the age rating and the App Privacy answers parse, and
the screenshots are PNGs at the sizes App Store Connect takes for the 6.9-inch iPhone and the 13-inch
iPad, one to ten of each. Prints nothing and succeeds when the listing passes; otherwise prints one
line a problem and fails.

usage: check-listing.py <fastlane directory>
"""

import json
import pathlib
import struct
import sys

LANGUAGE = "en-US"

# Each text file of a language: (required, the most characters App Store Connect takes).
TEXTS = {
    "name.txt": (True, 30),
    "subtitle.txt": (False, 30),
    "description.txt": (True, 4000),
    "keywords.txt": (True, 100),
    "promotional_text.txt": (False, 170),
    "release_notes.txt": (False, 4000),
    "support_url.txt": (True, None),
    "marketing_url.txt": (False, None),
    "privacy_url.txt": (True, None),
}
URLS = {"support_url.txt", "marketing_url.txt", "privacy_url.txt"}

# App Store Connect's category identifiers (deliver's primary_category and secondary_category).
CATEGORIES = {
    "BOOKS", "BUSINESS", "DEVELOPER_TOOLS", "EDUCATION", "ENTERTAINMENT", "FINANCE", "FOOD_AND_DRINK",
    "GAMES", "GRAPHICS_AND_DESIGN", "HEALTH_AND_FITNESS", "LIFESTYLE", "MAGAZINES_AND_NEWSPAPERS",
    "MEDICAL", "MUSIC", "NAVIGATION", "NEWS", "PHOTO_AND_VIDEO", "PRODUCTIVITY", "REFERENCE",
    "SHOPPING", "SOCIAL_NETWORKING", "SPORTS", "STICKERS", "TRAVEL", "UTILITIES", "WEATHER",
}

# The screenshot sizes App Store Connect takes for each display it requires, upright or sideways.
DISPLAYS = {
    "6.9-inch iPhone": {(1320, 2868), (1290, 2796), (1260, 2736)},
    "13-inch iPad": {(2064, 2752), (2048, 2732)},
}
DISPLAYS = {name: sizes | {(height, width) for width, height in sizes} for name, sizes in DISPLAYS.items()}
MOST_SCREENSHOTS = 10

AGE_RATING_LEVELS = {"NONE", "INFREQUENT_OR_MILD", "FREQUENT_OR_INTENSE", "INFREQUENT", "FREQUENT"}
PRIVACY_CATEGORIES = {
    "PAYMENT_INFORMATION", "CREDIT_AND_FRAUD", "OTHER_FINANCIAL_INFO", "PRECISE_LOCATION", "SENSITIVE_INFO",
    "PHYSICAL_ADDRESS", "EMAIL_ADDRESS", "NAME", "PHONE_NUMBER", "OTHER_CONTACT_INFO", "CONTACTS",
    "EMAILS_OR_TEXT_MESSAGES", "PHOTOS_OR_VIDEOS", "AUDIO", "GAMEPLAY_CONTENT", "CUSTOMER_SUPPORT",
    "OTHER_USER_CONTENT", "BROWSING_HISTORY", "SEARCH_HISTORY", "USER_ID", "DEVICE_ID", "PURCHASE_HISTORY",
    "PRODUCT_INTERACTION", "ADVERTISING_DATA", "OTHER_USAGE_DATA", "CRASH_DATA", "PERFORMANCE_DATA",
    "OTHER_DIAGNOSTIC_DATA", "OTHER_DATA", "HEALTH", "FITNESS", "COARSE_LOCATION",
}
PRIVACY_PURPOSES = {
    "THIRD_PARTY_ADVERTISING", "DEVELOPERS_ADVERTISING", "ANALYTICS", "PRODUCT_PERSONALIZATION",
    "APP_FUNCTIONALITY", "OTHER_PURPOSES",
}
PRIVACY_PROTECTIONS = {"DATA_USED_TO_TRACK_YOU", "DATA_LINKED_TO_YOU", "DATA_NOT_LINKED_TO_YOU", "DATA_NOT_COLLECTED"}

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def text(path):
    return path.read_text(encoding="utf-8").strip() if path.is_file() else ""


def texts(metadata):
    language = metadata / LANGUAGE
    for name, (required, limit) in TEXTS.items():
        value = text(language / name)
        if not value:
            if required:
                yield f"{LANGUAGE}/{name} is missing or empty."
            continue
        if limit is not None and len(value) > limit:
            yield f"{LANGUAGE}/{name} has {len(value)} characters; App Store Connect takes {limit}."
        if name in URLS and not value.startswith("https://"):
            yield f"{LANGUAGE}/{name} isn't an https URL."
    if len(text(language / "name.txt")) == 1:
        yield f"{LANGUAGE}/name.txt has 1 character; App Store Connect needs 2."
    keywords = text(language / "keywords.txt")
    if keywords and len(keywords.encode("utf-8")) > 100:
        yield f"{LANGUAGE}/keywords.txt has {len(keywords.encode('utf-8'))} bytes; App Store Connect takes 100."


def categories(metadata):
    primary = text(metadata / "primary_category.txt")
    secondary = text(metadata / "secondary_category.txt")
    if not primary:
        yield "primary_category.txt is missing or empty."
    elif primary not in CATEGORIES:
        yield f"primary_category.txt names {primary}, which isn't an App Store category."
    if secondary and secondary not in CATEGORIES:
        yield f"secondary_category.txt names {secondary}, which isn't an App Store category."
    if primary and primary == secondary:
        yield "secondary_category.txt is the same as the primary category."
    if not text(metadata / "copyright.txt"):
        yield "copyright.txt is missing or empty."


def age_rating(fastlane):
    path = fastlane / "age_rating.json"
    try:
        answers = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        yield "age_rating.json is missing or isn't JSON."
        return
    if not isinstance(answers, dict) or not answers:
        yield "age_rating.json isn't an object of answers."
        return
    for key, value in sorted(answers.items()):
        if not isinstance(value, bool) and value not in AGE_RATING_LEVELS:
            yield f"age_rating.json answers {key} with {value!r}, which is neither true, false nor a level."


def privacy(fastlane):
    path = fastlane / "app_privacy_details.json"
    try:
        usages = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        yield "app_privacy_details.json is missing or isn't JSON."
        return
    if not isinstance(usages, list) or not usages:
        yield "app_privacy_details.json isn't a list of data types."
        return
    for usage in usages:
        protections = set(usage.get("data_protections") or [])
        if not protections or not protections <= PRIVACY_PROTECTIONS:
            yield f"app_privacy_details.json has an entry with data protections {sorted(protections)}."
            continue
        if protections == {"DATA_NOT_COLLECTED"}:
            continue
        category = usage.get("category")
        purposes = set(usage.get("purposes") or [])
        if category not in PRIVACY_CATEGORIES:
            yield f"app_privacy_details.json names {category}, which isn't an App Privacy data type."
        if not purposes or not purposes <= PRIVACY_PURPOSES:
            yield f"app_privacy_details.json gives {category} the purposes {sorted(purposes)}."


def png_size(path):
    with path.open("rb") as file:
        header = file.read(24)
    if len(header) < 24 or header[:8] != PNG_SIGNATURE or header[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", header[16:24])


def screenshots(fastlane):
    directory = fastlane / "screenshots" / LANGUAGE
    counts = {name: 0 for name in DISPLAYS}
    for path in sorted(directory.glob("*")) if directory.is_dir() else []:
        if path.name.startswith("."):
            continue
        size = png_size(path) if path.suffix.lower() == ".png" else None
        if size is None:
            yield f"screenshots/{LANGUAGE}/{path.name} isn't a PNG."
            continue
        display = next((name for name, sizes in DISPLAYS.items() if size in sizes), None)
        if display is None:
            yield f"screenshots/{LANGUAGE}/{path.name} is {size[0]} x {size[1]}, a size App Store Connect doesn't take."
            continue
        counts[display] += 1
    for display, count in counts.items():
        if count == 0:
            yield f"No {display} screenshot in screenshots/{LANGUAGE}: run just app-store-screenshots."
        elif count > MOST_SCREENSHOTS:
            yield f"{count} {display} screenshots in screenshots/{LANGUAGE}; App Store Connect takes {MOST_SCREENSHOTS}."


def problems(fastlane):
    metadata = fastlane / "metadata"
    yield from texts(metadata)
    yield from categories(metadata)
    yield from age_rating(fastlane)
    yield from privacy(fastlane)
    yield from screenshots(fastlane)


def main(arguments):
    if len(arguments) != 1:
        print("usage: check-listing.py <fastlane directory>", file=sys.stderr)
        return 2
    found = list(problems(pathlib.Path(arguments[0])))
    for problem in found:
        print(problem, file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
