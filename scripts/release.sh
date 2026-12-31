#!/bin/bash
#
# Runs the checks, then raises the app version and the build number in the Xcode project.
# It does not commit, tag or upload anything. Usage: scripts/release.sh <patch|minor|major>

set -euo pipefail

fail() {
  echo "error: $*" >&2
  exit 1
}

usage() {
  echo "Usage: scripts/release.sh <patch|minor|major>" >&2
  exit 1
}

[[ $# -eq 1 ]] || usage
bump="$1"
case "$bump" in
  patch | minor | major) ;;
  *) usage ;;
esac

cd "$(dirname "${BASH_SOURCE[0]}")/.."

project="NetworkTracker.xcodeproj/project.pbxproj"

# Prints each different value of a build setting: one line if Debug and Release agree.
setting() {
  sed -n "s/^[[:space:]]*$1 = \(.*\);\$/\1/p" "$2" | sort -u
}

# Read before the checks, because those take minutes.
version=$(setting MARKETING_VERSION "$project")
build=$(setting CURRENT_PROJECT_VERSION "$project")
number='(0|[1-9][0-9]*)'
[[ "$build" =~ ^$number$ ]] ||
  fail "expected one whole build number for Debug and Release, found: ${build//$'\n'/, }"
[[ "$version" =~ ^$number\.$number\.$number$ ]] ||
  fail "expected one X.Y.Z version for Debug and Release, found: ${version//$'\n'/, }"
major="${BASH_REMATCH[1]}"
minor="${BASH_REMATCH[2]}"
patch="${BASH_REMATCH[3]}"

case "$bump" in
  patch) new_version="$major.$minor.$((patch + 1))" ;;
  minor) new_version="$major.$((minor + 1)).0" ;;
  major) new_version="$((major + 1)).0.0" ;;
esac
new_build=$((build + 1))

echo "Checking formatting"
xcrun swift format lint --strict --recursive App Packages/NetworkTrackerKit/Sources \
  Packages/NetworkTrackerKit/Tests Packages/NetworkTrackerKit/Package.swift

echo "Running unit tests"
swift test --package-path Packages/NetworkTrackerKit

echo "Building"
xcodebuild -project NetworkTracker.xcodeproj -scheme NetworkTracker \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData -quiet build

echo "Changing the version"
# Edit a copy, so that a failure never leaves a half-edited project.
edited=$(mktemp)
trap 'rm -f "$edited"' EXIT
sed -e "s/\(MARKETING_VERSION = \).*;\$/\1$new_version;/" \
  -e "s/\(CURRENT_PROJECT_VERSION = \).*;\$/\1$new_build;/" "$project" >"$edited"
plutil -lint -s "$edited" || fail "the edited project is not valid"
[[ "$(setting MARKETING_VERSION "$edited")" == "$new_version" ]] ||
  fail "the version could not be changed"
[[ "$(setting CURRENT_PROJECT_VERSION "$edited")" == "$new_build" ]] ||
  fail "the build number could not be changed"
# Copied, not moved, because mktemp files are readable only by their owner.
cp "$edited" "$project"

echo "Bumped $version (build $build) to $new_version (build $new_build)"
