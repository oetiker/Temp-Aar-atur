#!/usr/bin/env bash
# Build the App Store .ipa of a release, signed by Xcode's automatic
# (cloud-managed) signing through an App Store Connect API key.
#
#   tool/release/build-ios.sh VERSION OUTDIR
#
# Needs ASC_KEY_P8 (the contents of the .p8 key file), ASC_KEY_ID and
# ASC_ISSUER; the key must have the Admin role for cloud signing.
# Writes OUTDIR/temperaare-VERSION.ipa with the build number of
# tool/release/lib.sh. Nothing is uploaded here: the release publish
# uploads the file after the release pull request merges.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"

if [ $# -ne 2 ]; then
  echo "usage: $0 VERSION OUTDIR" >&2
  exit 2
fi
version=$1
out=$2
require_env ASC_KEY_P8 ASC_KEY_ID ASC_ISSUER
number=$(build_number "$version")

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
key="$work/AuthKey_$ASC_KEY_ID.p8"
printf '%s\n' "$ASC_KEY_P8" > "$key"
auth=(-allowProvisioningUpdates
  -authenticationKeyPath "$key"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER")

cd "$here/../.."
# Compiles the Flutter part and writes the version into
# ios/Flutter/Generated.xcconfig, which the archive below reads.
flutter build ios --release --no-codesign \
  --build-name "$version" --build-number "$number"

xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$work/Runner.xcarchive" "${auth[@]}" archive

xcodebuild -exportArchive -archivePath "$work/Runner.xcarchive" \
  -exportOptionsPlist "$here/ExportOptions.plist" \
  -exportPath "$work/export" "${auth[@]}"

mkdir -p "$out"
cp "$work"/export/*.ipa "$out/temperaare-$version.ipa"
echo "built $out/temperaare-$version.ipa (build $number)"
