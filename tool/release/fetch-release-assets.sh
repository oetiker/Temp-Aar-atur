#!/usr/bin/env bash
# Download files of a (draft) GitHub release by release id.
#
#   tool/release/fetch-release-assets.sh RELEASE_ID OUTDIR PATTERN...
#
# Fetches every asset whose name matches one of the shell PATTERNs (such as
# 'temperaare-*.aab') into OUTDIR and fails when a pattern matches nothing.
# Draft assets are only served through the API by asset id, so this uses
# `gh api` (GH_TOKEN, GITHUB_REPOSITORY) rather than the browser URL.
set -euo pipefail
if [ $# -lt 3 ]; then
  echo "usage: $0 RELEASE_ID OUTDIR PATTERN..." >&2
  exit 2
fi
release=$1
out=$2
shift 2
repo=${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is unset}

mkdir -p "$out"
assets=$(gh api --paginate "repos/$repo/releases/$release/assets?per_page=100" \
  --jq '.[] | "\(.id) \(.name)"')
for pattern in "$@"; do
  found=0
  while read -r id name; do
    [ -n "$id" ] || continue
    # shellcheck disable=SC2254
    case "$name" in
      $pattern)
        gh api -H 'Accept: application/octet-stream' \
          "repos/$repo/releases/assets/$id" > "$out/$name"
        echo "fetched $name"
        found=1
        ;;
    esac
  done <<< "$assets"
  if [ "$found" = 0 ]; then
    echo "error: release $release has no asset matching $pattern" >&2
    exit 1
  fi
done
