#!/usr/bin/env bash
# Checks that every file the plugin would download exists upstream, for every
# version that bin/list-all offers and every platform, and that bin/list-all
# offers the latest release.

set -euo pipefail

# shellcheck source=../lib/utils.bash
source "$(dirname "${BASH_SOURCE[0]}")/../lib/utils.bash"

urls=()
versions=$(list_versions)
for version in $versions; do
  for platform in linux linux_arm64 darwin darwin_arm64; do
    if [[ "$platform" == *_arm64 ]] && ! version_at_least "$version" 0.6.8; then
      continue
    fi
    urls+=("$(get_download_url "$version" "$platform")")
    bundle_url=$(get_bundle_url "$version" "$platform")
    if [ -n "$bundle_url" ]; then
      urls+=("$bundle_url")
    fi
  done
done

# list_versions leaves out a new version whose files it can't find, so a rename
# upstream shows up as a latest release that isn't offered.
newest="${versions##*$'\n'}"
latest=$(curl -sSI --retry 3 --connect-timeout 30 -o /dev/null -w '%{redirect_url}' "$GH_REPO/releases/latest")
if [[ "$latest" != */tag/"$newest" && "$latest" != */tag/v"$newest" ]]; then
  printf 'The latest release is %s, but the newest version offered is %s.\n' "$latest" "$newest" >&2
  exit 1
fi

# One curl for all of them, so that it can reuse the connection.
args=()
for url in "${urls[@]}"; do
  args+=(-o /dev/null "$url")
done
results=$(curl -sSI --retry 3 --connect-timeout 30 -w '%{http_code} %{url_effective}\n' "${args[@]}")

# GitHub redirects to the file if it exists.
if broken=$(grep -v '^302 ' <<< "$results"); then
  printf 'These files are missing upstream:\n%s\n' "$broken" >&2
  exit 1
fi
printf 'All %d files of %d versions exist upstream, up to version %s.\n' \
  "${#urls[@]}" "$(wc -l <<< "$versions")" "$newest"
