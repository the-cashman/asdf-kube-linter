# shellcheck shell=bash
# bash reads this before each script, because BASH_ENV points here.

# The plugin calls Apple's arch by its path. It only works with -x86_64 if
# Rosetta 2 is installed.
function /usr/bin/arch {
  [ -n "${FAKE_ROSETTA:-}" ]
}

# Says whether the Mac has Apple Silicon, also to programs under Rosetta 2.
function /usr/sbin/sysctl {
  [ -n "${FAKE_APPLE_SILICON:-}" ] && echo 1
}
