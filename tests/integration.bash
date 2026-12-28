#!/usr/bin/env bash
# Installs kube-linter with the asdf in PATH and runs it. Tests the commit that
# is checked out, not uncommitted changes. Needs network access, and keeps out
# of the way of asdf's own directories.
#
# Usage: tests/integration.bash [!]<version>...
#
# A version can be "latest", or latest:<query>. "!" in front means that
# installing it has to fail.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# Without a template, mktemp ignores TMPDIR on macOS.
tmp=${TMPDIR:-/tmp}
test_dir=$(mktemp -d "${tmp%/}/asdf-kube-linter.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT

fail() {
  printf 'FAILED: %s\n' "$*" >&2
  exit 1
}

export HOME="$test_dir/home"
export ASDF_DATA_DIR="$test_dir/data"
export PATH="$ASDF_DATA_DIR/shims:$PATH"
mkdir "$HOME"
cd "$HOME"

# What the native executable is, in the words of file(1).
case "$(uname -m)" in
  arm64 | aarch64) native="arm64|aarch64" ;;
  *) native="x86[-_]64" ;;
esac

asdf --version
asdf plugin add kube-linter "$root"
[ "$(git -C "$ASDF_DATA_DIR/plugins/kube-linter" rev-parse HEAD)" = "$(git -C "$root" rev-parse HEAD)" ] ||
  fail "asdf doesn't use the commit in $root"

asdf help kube-linter
asdf list all kube-linter
latest=$(asdf latest kube-linter)
[[ "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "latest version: '$latest'"

installs="$ASDF_DATA_DIR/installs/kube-linter"

# Make bin/install fail. If the directory stayed, asdf 0.16.0 to 0.16.5 would take
# the version for installed.
printf '\n== %s, but the disk is full\n' "$latest"
mkdir "$test_dir/bin"
printf '#!/bin/sh\necho "cp: No space left on device" >&2\nexit 1\n' > "$test_dir/bin/cp"
chmod +x "$test_dir/bin/cp"
if PATH="$test_dir/bin:$PATH" asdf install kube-linter "$latest"; then
  fail "installing $latest should have failed"
fi
[ ! -e "$installs/$latest" ] || fail "the failed installation left $installs/$latest behind"

for argument in "$@"; do
  version="${argument#!}"
  printf '\n== %s\n' "$argument"

  if [ "$version" != "$argument" ]; then
    if asdf install kube-linter "$version"; then
      fail "installing $version should have failed"
    fi
    [ -z "$(find "$installs" -path "*/$version/*" 2> /dev/null)" ] || fail "$version left files behind"
    continue
  fi

  asdf install kube-linter "$version"
  case "$version" in
    latest) version="$latest" ;;
    latest:*) version=$(asdf latest kube-linter "${version#latest:}") ;;
  esac

  [ "$(cd "$installs/$version" && find . -type f)" = "./bin/kube-linter" ] ||
    fail "$version installed something else than bin/kube-linter"
  [ -z "$(find "$ASDF_DATA_DIR/downloads" -type f 2> /dev/null)" ] ||
    fail "$version left files in the download directory"

  # Runs asdf's shim. 0.4.0 to 0.6.4 print the commit after the version.
  printf 'kube-linter %s\n' "$version" > .tool-versions
  output=$(kube-linter version)
  printf 'kube-linter version: %s\n' "$output"
  [[ "$output" =~ ^v?"$version"(-|$) ]] || fail "$version says that it is $output"

  # Version 0.6.8 is the first one for arm64.
  description=$(file -b "$installs/$version/bin/kube-linter")
  printf 'file: %s\n' "$description"
  if [[ "$version" =~ ^0\.([0-5]\.|6\.[0-7]$) ]]; then
    expected="x86[-_]64"
  else
    expected="$native"
  fi
  grep -q -E "$expected" <<< "$description" || fail "$version is for another architecture"

  asdf uninstall kube-linter "$version"
  [ ! -e "$installs/$version" ] || fail "$version is still there after uninstalling it"
done

printf '\nPASSED: %s\n' "$*"
