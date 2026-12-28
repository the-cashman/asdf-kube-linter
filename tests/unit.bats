#!/usr/bin/env bats
# Tests the scripts in bin/ without network access: tests/stubs has stand-ins for
# curl, git, uname and arch. Nothing in here uses lib/utils.bash, so tags and
# file names are what upstream really uses, not what the plugin thinks they are.

bats_require_minimum_version 1.5.0

setup() {
  cd "$BATS_TEST_TMPDIR" || return
  cp "$BATS_TEST_DIRNAME/fixtures/tags.txt" tags

  export FAKE_OS=Linux FAKE_ARCH=x86_64 FAKE_LATEST=v0.8.3
  export ASDF_INSTALL_TYPE=version
  export ASDF_DOWNLOAD_PATH="$BATS_TEST_TMPDIR/download dir"
  export ASDF_INSTALL_PATH="$BATS_TEST_TMPDIR/install dir"
  # asdf creates both directories before it runs the plugin.
  mkdir "$ASDF_DOWNLOAD_PATH" "$ASDF_INSTALL_PATH"
}

# Runs a script in bin/. The short PATH makes macOS use its own bash 3.2.
plugin() {
  BASH_ENV="$BATS_TEST_DIRNAME/stubs/env.bash" PATH="$BATS_TEST_DIRNAME/stubs:/usr/bin:/bin" \
    "$BATS_TEST_DIRNAME/../bin/$1" "${@:2}"
}

# Publishes a kube-linter for the curl stub: publish <tag> <file name>
publish() {
  local dir="$BATS_TEST_TMPDIR/releases/$1"
  mkdir -p "$dir/src"
  # Like the real one, it only prints its version if it is asked to.
  # shellcheck disable=SC2016
  printf '#!/bin/sh\n[ "$1" = version ] && echo "%s %s"\n' "$1" "$2" > "$dir/src/kube-linter"
  case "$2" in
    *.tar.gz)
      touch "$dir/src/LICENSE" "$dir/src/README.md"
      tar -czf "$dir/$2" -C "$dir/src" LICENSE README.md kube-linter
      ;;
    *) cp "$dir/src/kube-linter" "$dir/$2" ;;
  esac
}

# Publishes a sigstore bundle: publish_bundle <tag> <platform> <file it is for>
publish_bundle() {
  local hash
  hash=$( (sha256sum "$3" 2> /dev/null || shasum -a 256 "$3") | cut -d ' ' -f 1)
  hash=$(printf '%b' "$(printf '%s' "$hash" | sed 's/../\\x&/g')" | base64)
  printf '{"mediaType":"application/vnd.dev.sigstore.bundle.v0.3+json","verificationMaterial":{"tlogEntries":[{"logId":{"keyId":"wNI9atQGlz+VWfO6LRygH4QUfY/8W4RFwiT5i5WRgB0="}}]},"messageSignature":{"messageDigest":{"algorithm":"SHA2_256","digest":"%s"},"signature":"MEYCIQCdPcsbK6BXOfWdM0jKFmIr"}}' \
    "$hash" > "$BATS_TEST_TMPDIR/releases/$1/kube-linter-$2.sigstore.json"
}

assert_success() {
  [ "$status" -eq 0 ] || {
    echo "exit code $status: $output $stderr"
    return 1
  }
}

# The script failed, and its last message contains this.
assert_failure() {
  if [ "$status" -ne 0 ] && [ -z "$output" ] &&
    [[ "${stderr##*$'\n'}" == "asdf-kube-linter: "*"$1"* ]]; then
    return
  fi
  echo "exit code $status, stdout: $output, stderr: $stderr"
  return 1
}

# bash 3.2 ignores a failing [[ ]] in the middle of a test, but not this.
assert_contains() {
  [[ "$1" == *"$2"* ]] || {
    echo "expected '$2' in: $1"
    return 1
  }
}

assert_empty() {
  [ -z "$(ls -A "$1")" ] || {
    echo "left in $1: $(ls -A "$1")"
    return 1
  }
}

assert_gone() {
  [ ! -e "$1" ] || {
    echo "still there: $1"
    return 1
  }
}

# Downloads a version and checks that it came from this file:
# assert_downloads <version> <OS> <architecture> <tag>/<file name>
assert_downloads() {
  echo "$*"
  publish "${4%/*}" "${4#*/}"
  publish_bundle "${4%/*}" "$(sed 's/^kube-linter-//; s/[.]tar[.]gz$//' <<< "${4#*/}")" "releases/${4%/*}/src/kube-linter"
  rm -f curl.log
  FAKE_OS="$2" FAKE_ARCH="$3" ASDF_INSTALL_VERSION="$1" run --separate-stderr plugin download
  assert_success
  [ "$(ls -A "$ASDF_DOWNLOAD_PATH")" = "kube-linter" ]
  [ "$("$ASDF_DOWNLOAD_PATH/kube-linter" version)" = "${4%/*} ${4#*/}" ]
  # Nothing else was tried first.
  [ "$(sed -n -e '1s/.* //p' curl.log)" = "https://github.com/stackrox/kube-linter/releases/download/$4" ]
}

@test "macOS runs the scripts with its own bash 3.2" {
  [ "$(uname -s)" = "Darwin" ] || skip "not on macOS"
  assert_contains "$(PATH=/usr/bin:/bin bash --version)" "version 3.2."
}

# bin/list-all

@test "list-all prints every version with downloads, oldest first, on one line" {
  publish v0.8.3 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "$output" = "0.0.2 0.0.3 0.0.4 0.1.0 0.1.1 0.1.2 0.1.3 0.1.4 0.1.5 0.1.6 0.2.0 0.2.1 0.2.2 0.2.3 0.2.4 0.2.5 0.2.6 0.3.0 0.4.0 0.5.0 0.5.1 0.6.0 0.6.1 0.6.2 0.6.3 0.6.4 0.6.5 0.6.6 0.6.7 0.6.8 0.7.0 0.7.1 0.7.2 0.7.3 0.7.4 0.7.5 0.7.6 0.8.1 0.8.3" ]
}

@test "list-all sorts by number" {
  printf 'x\trefs/tags/%s\n' v0.10.0 v0.9.10 v1.0.0 v0.9.9 > tags
  export FAKE_LATEST=v1.0.0
  publish v1.0.0 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "$output" = "0.9.9 0.9.10 0.10.0 1.0.0" ]
}

@test "list-all leaves out new tags that have no release yet" {
  printf 'x\trefs/tags/%s\n' v0.9.0 v0.9.1 v0.10.0 >> tags
  export FAKE_LATEST=v0.9.0
  publish v0.9.0 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "${output##* 0.7.6}" = " 0.8.1 0.8.3 0.9.0" ]
}

@test "list-all leaves out a new release that has no files yet" {
  printf 'x\trefs/tags/%s\n' v0.9.0 v0.9.1 >> tags
  export FAKE_LATEST=v0.9.1
  publish v0.8.3 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "${output##* 0.7.6}" = " 0.8.1 0.8.3" ]
}

@test "list-all and latest-stable leave out what upstream marks as a pre-release" {
  printf 'x\trefs/tags/%s\n' v0.9.0 >> tags
  publish v0.8.3 kube-linter-linux.tar.gz
  publish v0.9.0 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "${output##* 0.7.6}" = " 0.8.1 0.8.3" ]
  run --separate-stderr plugin latest-stable
  assert_success
  [ "$output" = "0.8.3" ]
}

@test "list-all stops at the latest release even if it can't be installed" {
  export FAKE_LATEST=v0.8.0
  publish v0.7.6 kube-linter-linux.tar.gz
  publish v0.8.3 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "${output##* 0.7.5}" = " 0.7.6" ]
}

@test "list-all leaves out pre-releases and tags that aren't versions" {
  # There is no 0.6.9, so it would show if one of these were taken for it.
  printf 'x\trefs/tags/%s\n' v0.6.9-rc.1 0.6.9.1 chart-0.6.9 v0.6 nightly >> tags
  publish v0.8.3 kube-linter-linux.tar.gz
  run --separate-stderr plugin list-all
  assert_success
  [ "${output##* 0.6.7}" = " 0.6.8 0.7.0 0.7.1 0.7.2 0.7.3 0.7.4 0.7.5 0.7.6 0.8.1 0.8.3" ]
}

@test "list-all on Linux arm64 only prints versions with a build for it" {
  publish v0.8.3 kube-linter-linux.tar.gz
  for arch in aarch64 arm64; do
    FAKE_ARCH="$arch" run --separate-stderr plugin list-all
    assert_success
    [ "$output" = "0.6.8 0.7.0 0.7.1 0.7.2 0.7.3 0.7.4 0.7.5 0.7.6 0.8.1 0.8.3" ]
  done
  FAKE_ARCH=aarch64 run --separate-stderr plugin latest-stable 0.5
  assert_failure "found no version for this machine that matches '0.5'"

  # Rosetta 2 can run the older ones on macOS.
  FAKE_OS=Darwin FAKE_ARCH=arm64 run --separate-stderr plugin list-all
  assert_success
  [ "${output%% *}" = "0.0.2" ]
}

@test "list-all prints new tags as well if it can't find out what is released" {
  printf 'x\trefs/tags/%s\n' v0.9.0 >> tags
  FAKE_CURL_FAILS=github.com run --separate-stderr plugin list-all
  assert_success
  [ "${output##* 0.7.6}" = " 0.8.1 0.8.3 0.9.0" ]
}

@test "list-all fails if git does" {
  FAKE_GIT_FAILS=1 run --separate-stderr plugin list-all
  assert_failure "could not list the tags of https://github.com/stackrox/kube-linter"
}

@test "list-all fails if there are no versions" {
  : > tags
  run --separate-stderr plugin list-all
  assert_failure "found no version for this machine"
}

# bin/latest-stable

@test "latest-stable prints the newest version if there is no query" {
  printf 'x\trefs/tags/%s\n' v0.9.0-rc.1 v0.9.0 >> tags
  publish v0.8.3 kube-linter-linux.tar.gz
  # asdf from 0.16 passes an empty query, older ones "[0-9]", mise none.
  for query in "" "[0-9]"; do
    run --separate-stderr plugin latest-stable "$query"
    assert_success
    [ "$output" = "0.8.3" ]
  done
  run --separate-stderr plugin latest-stable
  assert_success
  [ "$output" = "0.8.3" ]
}

@test "latest-stable prints the newest version that matches the query" {
  publish v0.8.3 kube-linter-linux.tar.gz
  publish v0.7.6 kube-linter-linux.tar.gz
  publish v0.6.8 kube-linter-linux.tar.gz
  publish 0.5.0 kube-linter-linux
  publish 0.0.4 kube-linter-linux.tar.gz
  while read -r query expected; do
    echo "$query"
    run --separate-stderr plugin latest-stable "$query"
    assert_success
    [ "$output" = "$expected" ]
  done << 'EOF'
0      0.8.3
0.7    0.7.6
0.7.   0.7.6
0.6    0.6.8
v0.6   0.6.8
0.5.0  0.5.0
0.0    0.0.4
EOF
}

@test "latest-stable doesn't confuse 0.1 with 0.10" {
  printf 'x\trefs/tags/%s\n' v0.10.0 >> tags
  export FAKE_LATEST=v0.10.0
  publish v0.10.0 kube-linter-linux.tar.gz
  publish 0.1.6 kube-linter-linux.tar.gz
  run --separate-stderr plugin latest-stable 0.1
  assert_success
  [ "$output" = "0.1.6" ]
}

@test "latest-stable with a query skips versions that never got files" {
  printf 'x\trefs/tags/%s\n' v0.8.4 v0.8.5 v0.9.0 >> tags
  export FAKE_LATEST=v0.9.0
  publish v0.8.3 kube-linter-linux.tar.gz
  publish v0.9.0 kube-linter-linux.tar.gz
  run --separate-stderr plugin latest-stable 0.8
  assert_success
  [ "$output" = "0.8.3" ]
  # The latest release, 0.8.5, 0.8.4 and 0.8.3.
  [ "$(wc -l < curl.log)" -eq 4 ]

  FAKE_CURL_FAILS=/download/ run --separate-stderr plugin latest-stable 0.8
  assert_success
  [ "$output" = "0.8.5" ]
}

@test "latest-stable fails if nothing matches" {
  publish v0.8.3 kube-linter-linux.tar.gz
  # The last one would match if the query were used as a pattern.
  for query in 7 0.8.2 0.80 "0?8"; do
    run --separate-stderr plugin latest-stable "$query"
    assert_failure "found no version for this machine that matches '$query'"
  done
}

# bin/download: which file

@test "download: up to 0.4.0 there are tar.gz files and tags without v" {
  assert_downloads 0.0.2 Linux x86_64 0.0.2/kube-linter-linux.tar.gz
  assert_downloads 0.0.2 Darwin x86_64 0.0.2/kube-linter-darwin.tar.gz
  assert_downloads 0.4.0 Linux x86_64 0.4.0/kube-linter-linux.tar.gz
  assert_downloads 0.4.0 Darwin x86_64 0.4.0/kube-linter-darwin.tar.gz
}

@test "download: from 0.5.0 to 0.6.0 there are plain executables and tags without v" {
  assert_downloads 0.5.0 Linux x86_64 0.5.0/kube-linter-linux
  assert_downloads 0.5.0 Darwin x86_64 0.5.0/kube-linter-darwin
  assert_downloads 0.6.0 Linux x86_64 0.6.0/kube-linter-linux
  assert_downloads 0.6.0 Darwin x86_64 0.6.0/kube-linter-darwin
}

@test "download: from 0.6.1 to 0.6.7 there are plain executables and tags with v" {
  assert_downloads 0.6.1 Linux x86_64 v0.6.1/kube-linter-linux
  assert_downloads 0.6.1 Darwin x86_64 v0.6.1/kube-linter-darwin
  assert_downloads 0.6.7 Linux x86_64 v0.6.7/kube-linter-linux
  assert_downloads 0.6.7 Darwin x86_64 v0.6.7/kube-linter-darwin
}

@test "download: from 0.6.8 there are tar.gz files, also for arm64" {
  for version in 0.6.8 0.7.0 0.8.3 0.10.0 1.0.0; do
    assert_downloads "$version" Linux x86_64 "v$version/kube-linter-linux.tar.gz"
    assert_downloads "$version" Linux aarch64 "v$version/kube-linter-linux_arm64.tar.gz"
    assert_downloads "$version" Darwin x86_64 "v$version/kube-linter-darwin.tar.gz"
    assert_downloads "$version" Darwin arm64 "v$version/kube-linter-darwin_arm64.tar.gz"
  done
}

@test "download accepts a version with a v" {
  assert_downloads v0.7.2 Linux x86_64 v0.7.2/kube-linter-linux.tar.gz
}

# bin/download: platforms without a native build

@test "download uses the Intel build on Apple Silicon before 0.6.8 if Rosetta is there" {
  export FAKE_ROSETTA=1
  for version in 0.0.2 0.4.0; do
    assert_downloads "$version" Darwin arm64 "$version/kube-linter-darwin.tar.gz"
    assert_contains "$stderr" "$version has no Apple Silicon build: using the Intel build"
  done
  assert_downloads 0.6.7 Darwin arm64 v0.6.7/kube-linter-darwin
  assert_contains "$stderr" "0.6.7 has no Apple Silicon build: using the Intel build"
}

@test "download uses the native build on Apple Silicon even if Rosetta is there" {
  FAKE_ROSETTA=1 assert_downloads 0.6.8 Darwin arm64 v0.6.8/kube-linter-darwin_arm64.tar.gz
  [ "${stderr/Intel/}" = "$stderr" ]
}

@test "download uses the native build on Apple Silicon if asdf runs under Rosetta" {
  export FAKE_APPLE_SILICON=1 FAKE_ROSETTA=1
  assert_downloads 0.6.8 Darwin x86_64 v0.6.8/kube-linter-darwin_arm64.tar.gz
  assert_downloads 0.6.7 Darwin x86_64 v0.6.7/kube-linter-darwin
}

# Checks that a download fails before anything is requested:
# assert_refuses <version> <OS> <architecture> <message>
assert_refuses() {
  echo "$*"
  FAKE_OS="$2" FAKE_ARCH="$3" ASDF_INSTALL_VERSION="$1" run --separate-stderr plugin download
  assert_failure "$4"
  [ ! -e curl.log ]
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "download explains what to do on Apple Silicon before 0.6.8 without Rosetta" {
  assert_refuses 0.6.7 Darwin arm64 "install 0.6.8 or newer, or install Rosetta 2"
}

@test "download refuses versions before 0.6.8 on Linux arm64" {
  assert_refuses 0.6.7 Linux aarch64 "0.6.7 has no Linux arm64 build, only 0.6.8 and newer have one"
  assert_refuses 0.6.7 Linux arm64 "0.6.7 has no Linux arm64 build, only 0.6.8 and newer have one"
}

@test "download refuses other systems" {
  assert_refuses 0.8.3 FreeBSD amd64 "unsupported operating system FreeBSD"
  assert_refuses 0.8.3 Linux riscv64 "unsupported architecture riscv64"
}

@test "download refuses versions that upstream never released" {
  for version in 0.0.1 0.7.7 0.7.10 0.7.19 0.7.21 0.8.0 0.8.2; do
    assert_refuses "$version" Linux x86_64 "upstream tagged $version but released no downloads"
  done
}

@test "download refuses anything that isn't a version number" {
  # shellcheck disable=SC2016
  for version in "" latest 0.8 0.8.3.1 0.8.3-rc1 ../../0.8.3 '0.8.3;id' '$(id)'; do
    assert_refuses "$version" Linux x86_64 "'$version' is not a version number"
  done
}

@test "download and install refuse a git ref" {
  export ASDF_INSTALL_TYPE=ref
  assert_refuses main Linux x86_64 "can only install released versions, not ref:main"
  ASDF_INSTALL_VERSION=main run --separate-stderr plugin install
  assert_failure "can only install released versions, not ref:main"
  assert_gone "$ASDF_INSTALL_PATH"
}

# bin/download: checksums

@test "download verifies the checksum" {
  export ASDF_INSTALL_VERSION=0.8.1
  for platform in Linux:x86_64:linux Linux:aarch64:linux_arm64 Darwin:x86_64:darwin Darwin:arm64:darwin_arm64; do
    IFS=: read -r FAKE_OS FAKE_ARCH name <<< "$platform"
    publish v0.8.1 "kube-linter-$name.tar.gz"
    publish_bundle v0.8.1 "$name" releases/v0.8.1/src/kube-linter
    run --separate-stderr plugin download
    assert_success
    assert_contains "$stderr" "checksum verified"
    [ "$(ls -A "$ASDF_DOWNLOAD_PATH")" = "kube-linter" ]
  done
}

@test "download fails if the checksum doesn't match" {
  export ASDF_INSTALL_VERSION=0.8.1
  publish v0.8.1 kube-linter-linux.tar.gz
  publish_bundle v0.8.1 linux tags
  run --separate-stderr plugin download
  assert_failure "the checksum of the download does not match"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "download fails if there is no checksum in the bundle" {
  export ASDF_INSTALL_VERSION=0.8.1
  publish v0.8.1 kube-linter-linux.tar.gz
  echo '{"messageSignature":{}}' > releases/v0.8.1/kube-linter-linux.sigstore.json
  run --separate-stderr plugin download
  assert_failure "found no SHA-256 in"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "download fails if the bundle is missing or can't be downloaded" {
  export ASDF_INSTALL_VERSION=0.8.1
  publish v0.8.1 kube-linter-linux.tar.gz
  for failure in "" sigstore; do
    FAKE_CURL_FAILS="$failure" run --separate-stderr plugin download
    assert_failure "could not download the checksum, so 0.8.1 can't be verified: https://github.com/stackrox/kube-linter/releases/download/v0.8.1/kube-linter-linux.sigstore.json"
    assert_empty "$ASDF_DOWNLOAD_PATH"
  done
}

@test "download says so if upstream publishes no checksum" {
  assert_downloads 0.7.6 Linux x86_64 v0.7.6/kube-linter-linux.tar.gz
  assert_contains "$stderr" "no checksum for 0.7.6: not verified"
  run ! grep sigstore curl.log
}

# bin/download: failures

@test "download leaves nothing behind if the connection breaks" {
  export ASDF_INSTALL_VERSION=0.7.6
  publish v0.7.6 kube-linter-linux.tar.gz
  FAKE_CURL_FAILS=.tar.gz run --separate-stderr plugin download
  assert_failure "could not download kube-linter 0.7.6"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "download fails if the server is busy, even if curl exits with 0" {
  for ASDF_INSTALL_VERSION in 0.6.7 0.7.6; do
    export ASDF_INSTALL_VERSION
    FAKE_CURL_BUSY=/download/ run --separate-stderr plugin download
    assert_failure "could not download kube-linter $ASDF_INSTALL_VERSION"
    assert_empty "$ASDF_DOWNLOAD_PATH"
  done
}

@test "download accepts what a proxy has changed" {
  # 203 Non-Authoritative Information
  export FAKE_STATUS=203
  assert_downloads 0.7.6 Linux x86_64 v0.7.6/kube-linter-linux.tar.gz
}

@test "download leaves nothing behind if the file doesn't exist" {
  ASDF_INSTALL_VERSION=0.99.0 run --separate-stderr plugin download
  assert_failure "could not download kube-linter 0.99.0"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "download leaves nothing behind if the archive is broken" {
  export ASDF_INSTALL_VERSION=0.7.6
  publish v0.7.6 kube-linter-linux.tar.gz
  echo "not an archive" > releases/v0.7.6/kube-linter-linux.tar.gz
  run --separate-stderr plugin download
  assert_failure "could not extract"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "download removes the result of an earlier download if it fails" {
  touch "$ASDF_DOWNLOAD_PATH/kube-linter"
  ASDF_INSTALL_VERSION=0.99.0 run --separate-stderr plugin download
  assert_failure "could not download"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "every request has a time limit, and none has retries or GITHUB_API_TOKEN" {
  export GITHUB_API_TOKEN=secret-token ASDF_INSTALL_VERSION=0.8.3
  publish v0.8.3 kube-linter-linux.tar.gz
  publish_bundle v0.8.3 linux releases/v0.8.3/src/kube-linter
  run --separate-stderr plugin list-all
  assert_success
  run --separate-stderr plugin download
  assert_success
  # The latest release, whether it has files, the archive and the bundle.
  [ "$(wc -l < curl.log)" -eq 4 ]
  run ! grep -v -e "--connect-timeout 30 --speed-limit 1 --speed-time 120" curl.log
  [ "$(grep -c -e "--head" curl.log)" -eq 2 ]
  [ "$(grep -c -e "--max-time 10 --head" curl.log)" -eq 2 ]
  run ! grep -e "--retry" curl.log
  run ! grep secret-token curl.log
}

# bin/install

@test "install copies the executable to bin, and nothing else" {
  export ASDF_INSTALL_VERSION=0.8.3
  publish v0.8.3 kube-linter-linux.tar.gz
  publish_bundle v0.8.3 linux releases/v0.8.3/src/kube-linter
  run --separate-stderr plugin download
  assert_success
  run --separate-stderr plugin install
  assert_success
  [ "$(cd "$ASDF_INSTALL_PATH" && find . -type f)" = "./bin/kube-linter" ]
  [ "$("$ASDF_INSTALL_PATH/bin/kube-linter" version)" = "v0.8.3 kube-linter-linux.tar.gz" ]
  # asdf install --keep-download keeps it.
  [ -x "$ASDF_DOWNLOAD_PATH/kube-linter" ]
}

# Puts a script into the download directory and checks that it isn't installed:
# assert_not_installed <script> <message>
assert_not_installed() {
  mkdir -p "$ASDF_INSTALL_PATH"
  printf '%s' "$1" > "$ASDF_DOWNLOAD_PATH/kube-linter"
  chmod +x "$ASDF_DOWNLOAD_PATH/kube-linter"
  ASDF_INSTALL_VERSION=0.8.3 run --separate-stderr plugin install
  assert_failure "$2"
  assert_gone "$ASDF_INSTALL_PATH"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "install installs nothing if kube-linter doesn't run" {
  assert_not_installed 'echo "Bad CPU type in executable"; exit 86' \
    "does not work on this machine: Bad CPU type in executable"
}

@test "install installs nothing if the download isn't kube-linter" {
  # bash runs all of these successfully.
  assert_not_installed "" "the download is not kube-linter"
  assert_not_installed "exit 0" "the download is not kube-linter"
  assert_not_installed "echo hello" "the download is not kube-linter: hello"
}

@test "install leaves nothing behind if it can't write" {
  printf 'echo 0.8.3' > "$ASDF_DOWNLOAD_PATH/kube-linter"
  chmod +x "$ASDF_DOWNLOAD_PATH/kube-linter"
  touch "$ASDF_INSTALL_PATH/bin"
  ASDF_INSTALL_VERSION=0.8.3 run --separate-stderr plugin install
  assert_failure "could not copy kube-linter to"
  assert_gone "$ASDF_INSTALL_PATH"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "install leaves no part of the executable behind if the disk is full" {
  printf 'echo 0.8.3' > "$ASDF_DOWNLOAD_PATH/kube-linter"
  chmod +x "$ASDF_DOWNLOAD_PATH/kube-linter"
  FAKE_CP_FAILS=1 ASDF_INSTALL_VERSION=0.8.3 run --separate-stderr plugin install
  assert_failure "could not copy kube-linter to"
  assert_gone "$ASDF_INSTALL_PATH"
  assert_empty "$ASDF_DOWNLOAD_PATH"
}

@test "install fails if there is no download" {
  ASDF_INSTALL_VERSION=0.8.3 run --separate-stderr plugin install
  assert_failure "bin/download has to run first"
  assert_gone "$ASDF_INSTALL_PATH"
}

@test "install does nothing if a path is empty" {
  printf 'touch "%s/ran"; echo 0.8.3' "$BATS_TEST_TMPDIR" > "$ASDF_DOWNLOAD_PATH/kube-linter"
  chmod +x "$ASDF_DOWNLOAD_PATH/kube-linter"
  export ASDF_INSTALL_VERSION=0.8.3
  for name in ASDF_INSTALL_PATH ASDF_DOWNLOAD_PATH; do
    run --separate-stderr env "$name=" /bin/bash -c '"$1" 2>&1' bash "$BATS_TEST_DIRNAME/../bin/install"
    [ "$status" -ne 0 ]
    assert_contains "$output" "$name: parameter null or not set"
    assert_gone ran
    [ -d "$ASDF_INSTALL_PATH" ]
    [ -e "$ASDF_DOWNLOAD_PATH/kube-linter" ]
  done
}

# bin/help.*

@test "the help scripts print what asdf expects" {
  run --separate-stderr plugin help.overview
  assert_success
  [ -n "$output" ]
  run --separate-stderr plugin help.deps
  assert_success
  [ "$output" = $'bash\ncurl\ngit\ntar' ]
  run --separate-stderr plugin help.links
  assert_success
  run ! grep -v -E '^[A-Z][A-Za-z ]+:[[:space:]]https://[^[:space:]]+$' <<< "$output"
}
