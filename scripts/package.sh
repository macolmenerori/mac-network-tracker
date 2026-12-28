#!/bin/bash
#
# Makes a Release build and packs it as dist/NetworkTracker-<version>.zip, with a SHA-256 file.
# It uploads nothing. Usage: scripts/package.sh

set -euo pipefail

fail() {
  echo "error: $*" >&2
  exit 1
}

cd "$(dirname "${BASH_SOURCE[0]}")/.."

work="build/Package"
app="$work/DerivedData/Build/Products/Release/NetworkTracker.app"
binary="$app/Contents/MacOS/NetworkTracker"

# The source can also be a downloaded archive without git.
if commit=$(git rev-parse --short HEAD 2>/dev/null); then
  echo "Packaging commit $commit"
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "warning: there are uncommitted changes, so the zip will not match this commit" >&2
  fi
fi

# Always start clean, so that nothing from an earlier build can reach a release.
rm -rf "$work"
mkdir -p "$work"

echo "Building"
# Without DEPLOYMENT_POSTPROCESSING, the binary is not stripped and contains the full paths of the
# local source files.
xcodebuild -project NetworkTracker.xcodeproj -scheme NetworkTracker \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$work/DerivedData" \
  -onlyUsePackageVersionsFromResolvedFile -quiet \
  DEPLOYMENT_POSTPROCESSING=YES build

echo "Checking the app"
# One call per architecture, because lipo rejects several at once when the file comes first.
for arch in arm64 x86_64; do
  lipo "$binary" -verify_arch "$arch" || fail "the app was not built for $arch"
done

if LC_ALL=C grep -rqF -e "$HOME" -e "$PWD" "$app"; then
  fail "the app contains local paths"
fi

codesign --verify --deep --strict "$app"
signature=$(codesign --display --verbose=2 "$app" 2>&1)
[[ "$signature" == *"Signature=adhoc"* ]] || fail "the app does not have an ad-hoc signature"

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ -n "$version" ]] || fail "the app has no version"

zip="NetworkTracker-$version.zip"
# Extended attributes would become "._" files, which break the signature when the zip is extracted
# with a tool such as unzip.
ditto -c -k --norsrc --noextattr --keepParent "$app" "$work/$zip"
# Run inside the folder, so that the file lists only the name and works with "shasum -c" anywhere.
(cd "$work" && shasum -a 256 "$zip" >"$zip.sha256")

# Last, so that a failed run never leaves an incomplete zip in dist.
mkdir -p dist
mv -f "$work/$zip" "$work/$zip.sha256" dist/

echo "Created dist/$zip"
echo "Created dist/$zip.sha256"
cat "dist/$zip.sha256"
