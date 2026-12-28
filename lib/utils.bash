#!/usr/bin/env bash
# Shared by the scripts in bin/. All of it has to work with the bash 3.2 and the
# BSD tools that macOS ships.

set -euo pipefail

GH_REPO="https://github.com/stackrox/kube-linter"
TOOL_NAME="kube-linter"

# A download may be silent for two minutes, because some company proxies scan the
# whole file before they pass it on. After that it has failed. Failures in the
# first minute are tried again, even if the server asks to wait for longer.
CURL_OPTS=(--silent --show-error --proto "=https" --retry 3 --retry-max-time 60
  --connect-timeout 30 --speed-limit 1 --speed-time 120)

# What upstream publishes has changed over time:
#
#   0.0.2  first version with downloads: a tar.gz for x86_64, tag without a "v"
#   0.5.0  macOS gets a plain executable instead of a tar.gz, Linux gets both
#   0.6.1  tags start with a "v"
#   0.6.8  arm64 builds, and a tar.gz for every platform again
#   0.8.1  sigstore bundles, which contain the SHA-256 of the executable
#
# scripts/check-upstream.bash checks that the URLs built from this still exist.

log() {
  printf 'asdf-%s: %s\n' "$TOOL_NAME" "$*" >&2
}

fail() {
  log "$*"
  exit 1
}

# Succeeds if version $1 is the same as or newer than version $2.
version_at_least() {
  # No here-strings: up to bash 5.0 they need a temporary file, which a read-only
  # container doesn't allow.
  local IFS=. i
  # shellcheck disable=SC2206
  local -a have=($1) want=($2)
  for i in 0 1 2; do
    if ((10#${have[i]} > 10#${want[i]})); then return 0; fi
    if ((10#${have[i]} < 10#${want[i]})); then return 1; fi
  done
}

# Fails for the tags that upstream never made a release for, or an empty one.
has_downloads() {
  case "$1" in
    0.0.1 | 0.7.[7-9] | 0.7.1[0-9] | 0.7.2[01] | 0.8.0 | 0.8.2) return 1 ;;
  esac
}

# With the full path, because GNU coreutils has another arch command.
rosetta_works() {
  /usr/bin/arch -x86_64 /usr/bin/true 2> /dev/null
}

# Prints the architecture of the machine. If asdf runs under Rosetta 2, uname
# says x86_64 on Apple Silicon too.
get_arch() {
  if [ "$(uname -s)" = "Darwin" ] &&
    [ "$(/usr/sbin/sysctl -n hw.optional.arm64 2> /dev/null)" = "1" ]; then
    printf 'arm64\n'
  else
    uname -m
  fi
}

# Prints the platform as it is spelled in upstream's file names.
get_platform() {
  local version="$1" os arch

  case "$(uname -s)" in
    Linux) os="linux" ;;
    Darwin) os="darwin" ;;
    *) fail "unsupported operating system $(uname -s): only Linux and macOS are supported" ;;
  esac

  arch=$(get_arch)
  case "$arch" in
    x86_64 | amd64)
      printf '%s\n' "$os"
      return
      ;;
    arm64 | aarch64) ;;
    *) fail "unsupported architecture $arch: upstream only builds for x86_64 and arm64" ;;
  esac

  if version_at_least "$version" 0.6.8; then
    printf '%s_arm64\n' "$os"
  elif [ "$os" = "linux" ]; then
    fail "$version has no Linux arm64 build, only 0.6.8 and newer have one"
  elif rosetta_works; then
    log "$version has no Apple Silicon build: using the Intel build, which runs under Rosetta 2"
    printf '%s\n' "$os"
  else
    fail "$version has no Apple Silicon build: install 0.6.8 or newer, or install" \
      "Rosetta 2 to run the Intel build (softwareupdate --install-rosetta)"
  fi
}

# Prints the URL of the file to download for a version and platform.
get_download_url() {
  local version="$1" platform="$2" tag="$1" extension=".tar.gz"

  if version_at_least "$version" 0.6.1; then
    tag="v$version"
  fi
  if version_at_least "$version" 0.5.0 && ! version_at_least "$version" 0.6.8; then
    extension=""
  fi
  printf '%s\n' "$GH_REPO/releases/download/$tag/$TOOL_NAME-$platform$extension"
}

# Prints the URL of the sigstore bundle for a version and platform, or nothing
# if the version has none.
get_bundle_url() {
  local version="$1" platform="$2"

  if version_at_least "$version" 0.8.1; then
    printf '%s\n' "$GH_REPO/releases/download/v$version/$TOOL_NAME-$platform.sigstore.json"
  fi
}

# Looks at the status too, because curl 8.21 exits with 0 if the server is busy
# for longer than --retry-max-time.
fetch() {
  local url="$1" file="$2" status
  status=$(curl "${CURL_OPTS[@]}" --fail --location --output "$file" \
    --write-out '%{http_code}' "$url") && [[ "$status" == 2?? ]]
}

# Prints something about a URL without downloading it: look_up <format> <url>.
# The plugin works without the answer, so this doesn't wait long for it.
# --no-location is for people who have "location" in ~/.curlrc.
look_up() {
  curl "${CURL_OPTS[@]}" --retry 0 --max-time 10 --head --no-location \
    --output /dev/null --write-out "$1" "$2" 2> /dev/null
}

# Succeeds only if the server says that there is nothing at this URL, not if it
# can't be reached.
is_missing() {
  [ "$(look_up '%{http_code}' "$1")" = "404" ]
}

# Prints the version that github.com/stackrox/kube-linter/releases/latest
# redirects to, or nothing if that can't be found out.
latest_release() {
  local url
  url=$(look_up '%{redirect_url}' "$GH_REPO/releases/latest") || return 0
  if [[ "$url" =~ /releases/tag/v?([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
}

# Prints the versions that can be installed, oldest first, one per line. With a
# query, prints only those that start with it: 0.6 matches 0.6.8, but not 0.60.0.
list_versions() {
  local query="${1:-}" oldest="0.0.0" tags latest version count
  local -a versions

  # Nothing can run older versions there. On macOS, Rosetta 2 usually can.
  case "$(uname -s) $(uname -m)" in
    "Linux arm64" | "Linux aarch64") oldest="0.6.8" ;;
  esac

  # From /, because git fails in a directory with a broken .git. The limits end a
  # connection that hangs.
  tags=$(cd / && GIT_HTTP_LOW_SPEED_LIMIT=1 GIT_HTTP_LOW_SPEED_TIME=30 \
    git ls-remote --tags --refs "$GH_REPO") ||
    fail "could not list the tags of $GH_REPO"
  # What is newer than the latest release is a pre-release, or has no release yet.
  latest=$(latest_release)
  versions=()
  for version in $(
    printf '%s\n' "$tags" |
      sed -n -E 's|.*refs/tags/v?([0-9]+\.[0-9]+\.[0-9]+)$|\1|p' |
      sort -u -t. -k1,1n -k2,2n -k3,3n
  ); do
    if [ -n "$latest" ] && ! version_at_least "$latest" "$version"; then
      break
    fi
    if [[ "$version." == "${query:+$query.}"* ]] &&
      version_at_least "$version" "$oldest" && has_downloads "$version"; then
      versions+=("$version")
    fi
  done

  # The newest one may not have files, or not yet: 0.8.1 got them 11 minutes after
  # its release, and upstream has skipped many versions.
  count=${#versions[@]}
  while ((count > 0)) && is_missing "$(get_download_url "${versions[count - 1]}" linux)"; do
    count=$((count - 1))
  done

  if ((count == 0)); then
    [ -z "$query" ] || fail "found no version for this machine that matches '$query'"
    fail "found no version for this machine at $GH_REPO"
  fi
  printf '%s\n' "${versions[@]:0:count}"
}

list_all() {
  list_versions | paste -s -d ' ' -
}

# Prints the newest version, or the newest one that matches the query.
latest_stable() {
  local query="${1:-}" versions

  # asdf before 0.16 passes this if the user gave no query.
  if [ "$query" = "[0-9]" ]; then
    query=""
  fi
  query="${query#v}"
  query="${query%.}"

  versions=$(list_versions "$query")
  printf '%s\n' "${versions##*$'\n'}"
}

sha256() {
  if command -v sha256sum > /dev/null; then
    sha256sum < "$1"
  else
    shasum -a 256 < "$1"
  fi | cut -d ' ' -f 1
}

# Compares an executable with the SHA-256 in its sigstore bundle. This finds
# broken or mixed-up downloads. It doesn't check the signature, which would take
# cosign.
verify_checksum() {
  local version="$1" platform="$2" file="$3" bundle="$3.sigstore.json"
  local url expected actual

  url=$(get_bundle_url "$version" "$platform")
  if [ -z "$url" ]; then
    log "upstream publishes no checksum for $version: not verified"
    return
  fi
  fetch "$url" "$bundle" ||
    fail "could not download the checksum, so $version can't be verified: $url"

  expected=$(
    tr -d ' \n' < "$bundle" |
      sed -n -E 's/.*"messageDigest":\{"algorithm":"SHA2_256","digest":"([^"]+)".*/\1/p'
  )
  [ -n "$expected" ] || fail "found no SHA-256 in $url"
  # The bundle has the hash in base64, so turn ours from hex into that as well.
  actual=$(sha256 "$file")
  actual=$(printf '%b' "$(printf '%s' "$actual" | sed 's/../\\x&/g')" | base64)
  [ "$actual" = "$expected" ] || fail "the checksum of the download does not match $url"
  log "checksum verified"
}

require_version_install() {
  [ "$ASDF_INSTALL_TYPE" = "version" ] ||
    fail "can only install released versions, not $ASDF_INSTALL_TYPE:$ASDF_INSTALL_VERSION"
}

# Puts the executable, and nothing else, into ASDF_DOWNLOAD_PATH.
download_release() {
  local version platform url

  require_version_install
  # This plugin has always accepted v0.7.2 as well, so people may have that in
  # their .tool-versions. asdf-hadolint never did, so it doesn't.
  version="${ASDF_INSTALL_VERSION#v}"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    fail "'$ASDF_INSTALL_VERSION' is not a version number like 0.8.3"
  has_downloads "$version" ||
    fail "upstream tagged $version but released no downloads for it"
  platform=$(get_platform "$version")
  url=$(get_download_url "$version" "$platform")

  mkdir -p "$ASDF_DOWNLOAD_PATH"
  rm -f "$ASDF_DOWNLOAD_PATH/$TOOL_NAME"
  # Not local, because the trap runs after this function's variables are gone.
  work_dir=$(mktemp -d "$ASDF_DOWNLOAD_PATH/tmp.XXXXXX")
  trap 'rm -rf "$work_dir"' EXIT

  log "downloading $url"
  fetch "$url" "$work_dir/download" || fail "could not download $TOOL_NAME $version"
  case "$url" in
    *.tar.gz)
      # As root, tar would restore the owner, which many containers don't allow.
      tar --no-same-owner -xzf "$work_dir/download" -C "$work_dir" "$TOOL_NAME" ||
        fail "could not extract $url"
      ;;
    *) mv "$work_dir/download" "$work_dir/$TOOL_NAME" ;;
  esac
  verify_checksum "$version" "$platform" "$work_dir/$TOOL_NAME"

  chmod +x "$work_dir/$TOOL_NAME"
  mv "$work_dir/$TOOL_NAME" "$ASDF_DOWNLOAD_PATH/$TOOL_NAME"
}

install_version() {
  local source="${ASDF_DOWNLOAD_PATH:?}/$TOOL_NAME" bin_dir="${ASDF_INSTALL_PATH:?}/bin" output

  # A failure must not leave the install directory behind: asdf 0.16.0 to 0.16.5
  # would take it for an installed version. The download is of no use either.
  trap 'rm -rf "${ASDF_INSTALL_PATH:?}" "${ASDF_DOWNLOAD_PATH:?}/$TOOL_NAME"' EXIT

  require_version_install
  [ -f "$source" ] || fail "$source does not exist: bin/download has to run first"
  # Try it before anything is put into the install directory. It has to print a
  # version, because bash runs an empty file successfully too. That can be another
  # version than this one: 0.6.3 says that it is 0.6.2.
  output=$("$source" version 2>&1) || fail "the download does not work on this machine: $output"
  [[ "$output" =~ [0-9]+\.[0-9]+\.[0-9]+ ]] || fail "the download is not $TOOL_NAME: $output"

  { mkdir -p "$bin_dir" && cp "$source" "$bin_dir/$TOOL_NAME"; } ||
    fail "could not copy $TOOL_NAME to $bin_dir"
  trap - EXIT
  log "installed $TOOL_NAME $ASDF_INSTALL_VERSION"
}
