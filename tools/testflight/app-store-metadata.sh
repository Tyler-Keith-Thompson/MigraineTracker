#!/usr/bin/env bash
# `just app-store-metadata`: checks the App Store Connect API key and the contact App Review calls
# are there (check-credentials.sh), checks the listing under fastlane/ uploading nothing
# (check-listing.py), installs the gems when missing, then has fastlane deliver upload the text, the
# age rating, the review contact and the screenshots to the app's App Store version. It never uploads
# a build and never submits the app for review. Stops at the first check that fails, its one line
# saying why, before fastlane runs.
#
# usage: app-store-metadata.sh <repository>
set -euo pipefail

repository=$1
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

bash "$here/check-credentials.sh"
python3 "$here/check-listing.py" "$repository/fastlane"
cd "$repository"
# The gems' native extensions build with Xcode's clang (/usr/bin), as `just testflight` does.
bundle check >/dev/null 2>&1 || PATH="$(ruby -e 'print RbConfig::CONFIG["bindir"]'):/usr/bin:$PATH" bundle install
bundle exec fastlane app_store_metadata
