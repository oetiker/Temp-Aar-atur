# shellcheck shell=bash
# Shared helpers for the release scripts in tool/release/. Source it; it
# sets no shell options of its own.

# require_env NAME... -- fail, naming the first variable that is unset or
# empty. A missing secret in CI arrives as an empty string; without this
# check Gradle or Xcode would fall back to something that builds but cannot
# be released.
require_env() {
  local name
  for name in "$@"; do
    if [ -z "${!name:-}" ]; then
      echo "error: $name is empty or unset" >&2
      return 1
    fi
  done
}

# build_number X.Y.Z -- the store build number of a release:
# major*10000 + minor*100 + patch (1.9.0 -> 10900). It rises with every
# release on both stores and is above the last hand-made build (17).
# Minor and patch must stay below 100.
build_number() {
  local version=$1
  if ! [[ $version =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    echo "error: '$version' is not a X.Y.Z version" >&2
    return 1
  fi
  local major=$((10#${BASH_REMATCH[1]}))
  local minor=$((10#${BASH_REMATCH[2]}))
  local patch=$((10#${BASH_REMATCH[3]}))
  if [ "$minor" -ge 100 ] || [ "$patch" -ge 100 ]; then
    echo "error: $version: minor and patch must be below 100 for the build number" >&2
    return 1
  fi
  echo $((major * 10000 + minor * 100 + patch))
}
