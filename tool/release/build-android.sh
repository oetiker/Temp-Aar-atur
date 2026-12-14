#!/usr/bin/env bash
# Build the signed Android App Bundle of a release.
#
#   tool/release/build-android.sh VERSION OUTDIR
#
# Needs ANDROID_UPLOAD_KEYSTORE (the upload keystore, base64),
# ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS and ANDROID_KEY_PASSWORD.
# Writes OUTDIR/temperaare-VERSION.aab with the build number of
# tool/release/lib.sh. The keystore only ever lives in a temporary
# directory that is removed on exit.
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
require_env ANDROID_UPLOAD_KEYSTORE ANDROID_KEYSTORE_PASSWORD \
  ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD
number=$(build_number "$version")

secrets=$(mktemp -d)
trap 'rm -rf "$secrets"' EXIT
printf '%s' "$ANDROID_UPLOAD_KEYSTORE" | base64 --decode > "$secrets/upload.jks"
# Java properties treat a backslash as an escape; the passwords must not
# contain one.
{
  printf 'storeFile=%s\n' "$secrets/upload.jks"
  printf 'storePassword=%s\n' "$ANDROID_KEYSTORE_PASSWORD"
  printf 'keyAlias=%s\n' "$ANDROID_KEY_ALIAS"
  printf 'keyPassword=%s\n' "$ANDROID_KEY_PASSWORD"
} > "$secrets/key.properties"
export ANDROID_KEY_PROPERTIES="$secrets/key.properties"

cd "$here/../.."
flutter build appbundle --release \
  --build-name "$version" --build-number "$number"

mkdir -p "$out"
cp build/app/outputs/bundle/release/app-release.aab "$out/temperaare-$version.aab"
echo "built $out/temperaare-$version.aab (build $number)"
