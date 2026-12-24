"""Prints TestFlight's "What to Test" for the next upload: what changed since the latest
`testflight/<number>` tag (the last 20 commits before the first upload), in words for a tester.

Each item is one line, with its key: the commits whose subjects start with the same key
(`[main] - MT-125: …`) make one item, and a commit without a key is an item of its own. An item's
line comes from the newest of its commits with a `Tester:` trailer, written with the change:

    Tester: New: Adding a past migraine takes one tap, with Undo.
    Tester: Improved: …
    Tester: Fixed: …
    Tester: none

`none` marks work a tester never sees. An item with no such trailer falls back to its oldest
commit's subject, without `[main] - ` and the key, cut after its first sentence, under Improved
(Fixed when it starts with "Fix"); or, when every one of its commits touches only the build, the
tests, CI or the docs for agents (TOOLING), it counts as unseen. The lines are grouped under New,
Improved and Fixed, newest first, and the unseen items are gathered in one "Behind the scenes" line.
The whole is held to 4,000 characters, App Store Connect's limit, by leaving out lines from the
bottom and ending with "…and N smaller changes". Nothing but git and the checkout is read.

usage: changelog.py [repository]
"""

import re
import subprocess
import sys

LIMIT = 4000
LINE_LIMIT = 300
FIRST_UPLOAD_COMMITS = 20
GROUPS = ["New", "Improved", "Fixed"]
# A key and whatever short qualifier follows it before the colon ("MT-95, step 1:", "MT-84, MT-85:").
KEY = re.compile(r"^([A-Z][A-Z0-9]*-[0-9]+)\b(?:[^:]{0,40}:)?\s*")
PREFIX = re.compile(r"^\[[^]]*\] - ")
TOOLING_PREFIXES = (".github/", ".kanban/", "tools/", "fastlane/", "scripts/", "docs/agents/", "Tests/", "xcode/", "Apps/MigraineTrackerSmokeTests/", "Apps/MigraineTrackerWatchLaunchTests/")
TOOLING_FILES = {"justfile", "AGENTS.md", "CLAUDE.md", "README.md", "Gemfile", "Gemfile.lock", ".bazelrc", ".bazelversion", ".gitignore", ".swiftlint.yml", ".swiftlint-tests.yml", ".template.json"}


def git(repository, *arguments):
    return subprocess.run(["git", "-C", repository, *arguments], check=True, capture_output=True, text=True).stdout


def commits(repository):
    """Each commit in the range, newest first: its subject, its Tester trailers and its files."""
    described = subprocess.run(["git", "-C", repository, "describe", "--tags", "--abbrev=0", "--match", "testflight/*"], capture_output=True, text=True)
    range_ = [f"{described.stdout.strip()}..HEAD"] if described.returncode == 0 else ["-n", str(FIRST_UPLOAD_COMMITS), "HEAD"]
    log = git(repository, "log", "--format=%H%x1f%s%x1f%(trailers:key=Tester,valueonly,separator=%x1d)%x1e", *range_)
    for record in log.split("\x1e"):
        if not record.strip():
            continue
        sha, subject, trailers = record.strip("\n").split("\x1f")
        files = git(repository, "diff-tree", "--no-commit-id", "--name-only", "-r", "--root", sha).split()
        yield {"subject": subject.strip(), "trailers": [value.strip() for value in trailers.split("\x1d") if value.strip()], "files": files}


def is_tooling(path):
    return path in TOOLING_FILES or path.startswith(TOOLING_PREFIXES)


def first_sentence(text):
    sentence = re.match(r"(.*?[.!?])(\s|$)", text)
    return sentence.group(1) if sentence else text


def finished(text, key):
    """The line as a tester reads it: capitalized, ending in a stop, short enough, with its key."""
    text = text.strip()
    text = text[:1].upper() + text[1:]
    if text and text[-1] not in ".!?)":
        text += "."
    if len(text) > LINE_LIMIT:
        text = text[:LINE_LIMIT - 1].rstrip() + "\u2026"
    return f"{text} ({key})" if key and key not in text else text


def items(history):
    """Each item, newest first: its key, its group (None when unseen) and its line."""
    grouped = {}
    for commit in history:
        subject = PREFIX.sub("", commit["subject"])
        match = KEY.match(subject)
        key = match.group(1) if match else None
        commit["rest"] = subject[match.end():] if match else subject
        grouped.setdefault(key or object(), (key, []))[1].append(commit)
    for key, members in grouped.values():
        trailer = next((commit["trailers"][-1] for commit in members if commit["trailers"]), None)
        if trailer is not None:
            group, _, line = trailer.partition(":")
            if trailer.strip().lower() == "none":
                yield key, None, None
            elif group.strip().capitalize() in GROUPS and line.strip():
                yield key, group.strip().capitalize(), finished(line, key)
            else:
                yield key, "Improved", finished(trailer, key)
            continue
        seen = [commit for commit in members if not commit["files"] or not all(map(is_tooling, commit["files"]))]
        if not seen:
            yield key, None, None
            continue
        line = first_sentence(seen[-1]["rest"])
        yield key, "Fixed" if line.lower().startswith("fix") else "Improved", finished(line, key)


def numeric_key(key):
    project, _, number = key.rpartition("-")
    return project, int(number)


def render(lines, unseen, dropped):
    """The text: each group's lines under its name, then the unseen ones and the ones left out."""
    sections = []
    for group in GROUPS:
        group_lines = [line for line_group, line in lines if line_group == group]
        if group_lines:
            sections.append("\n".join([group, *(f"- {line}" for line in group_lines)]))
    if unseen:
        keys = sorted({key for key in unseen if key}, key=numeric_key)
        count = len(unseen)
        sentence = f"Behind the scenes: {count} change{'' if count == 1 else 's'} to how Headfront is built and tested"
        sections.append(sentence + (f" ({', '.join(keys)})." if keys else "."))
    if dropped:
        sections.append(f"\u2026and {dropped} smaller change{'' if dropped == 1 else 's'}.")
    return "\n\n".join(sections)


def notes(history):
    found = list(items(history))
    if not found:
        return "Fixes and improvements."
    lines = [(group, line) for _, group, line in found if group]
    unseen = [key for key, group, _ in found if not group]
    dropped = 0
    text = render(lines, unseen, dropped)
    # Left out from the bottom: the unseen line first, as its items are the least a tester sees,
    # then the lines of the last group up.
    while len(text) > LIMIT:
        if unseen:
            dropped += len(unseen)
            unseen = []
        else:
            lines = sorted(lines, key=lambda entry: GROUPS.index(entry[0]))
            lines.pop()
            dropped += 1
        text = render(lines, unseen, dropped)
    return text


if __name__ == "__main__":
    print(notes(list(commits(sys.argv[1] if len(sys.argv) > 1 else "."))))
