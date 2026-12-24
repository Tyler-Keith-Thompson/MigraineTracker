#!/usr/bin/env bash
# Prints TestFlight's "What to Test" for the next upload, for `just testflight`: a line for each
# commit since the latest `testflight/<number>` tag (the last 20 commits before the first upload),
# newest first, its subject without the `[main] - ` prefix and cut after its first sentence, as the
# project's subjects run long. The whole is held to 4,000 characters, App Store Connect's limit,
# by leaving out the oldest lines that don't fit (a first line longer than that is cut short).
#
# usage: changelog.sh [repository]
set -euo pipefail

repository=${1:-.}
if latest=$(git -C "$repository" describe --tags --abbrev=0 --match 'testflight/*' 2>/dev/null); then
    range=("$latest..HEAD")
else
    range=(-n 20 HEAD)
fi
git -C "$repository" log --format=%s "${range[@]}" | python3 -I -c '
import re, sys
limit = 4000
lines = []
for subject in sys.stdin.read().splitlines():
    subject = re.sub(r"^\[[^]]*\] - ", "", subject.strip())
    sentence = re.match(r"(.*?[.!?])(\s|$)", subject)
    line = "- " + (sentence.group(1) if sentence else subject)
    if len("\n".join(lines + [line])) > limit:
        if not lines:
            lines.append(line[:limit - 1] + "\u2026")
        break
    lines.append(line)
print("\n".join(lines) if lines else "- Fixes and improvements.")
'
