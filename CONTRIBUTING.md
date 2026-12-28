# Contributing

Issues and pull requests are welcome.

## Tests

The tools for this are in `.tool-versions`:

```shell
for tool in actionlint bats shellcheck shfmt; do asdf plugin add "$tool"; done
asdf install
```

- `scripts/lint.bash` checks the scripts and workflows, and `scripts/format.bash`
  fixes the formatting.
- `bats tests` runs the unit tests. They don't need network access.
- `tests/integration.bash 0.6.7 latest` installs these versions with your asdf, runs
  them and uninstalls them, all in a temporary directory. It tests the last commit,
  not uncommitted changes.
- `scripts/check-upstream.bash` checks that the files of all versions exist upstream.

GitHub Actions runs all of them for every pull request, on Linux and macOS. The last two
also run once a day.

## Things to know

- `lib/utils.bash` has all the code. The scripts in `bin/`, which
  [asdf runs](https://asdf-vm.com/plugins/create.html), only call it.
- The scripts have to work with what macOS ships: bash 3.2 and BSD tools. That rules
  out associative arrays, `mapfile`, `sort -V`, `sed -i` and `grep -P`, for example.
- If upstream renames its files or tags, the daily test fails. Add the change to the
  list at the top of `lib/utils.bash` and to `get_download_url`, and test the
  versions on both sides of it in `tests/unit.bats` and `.github/workflows/build.yml`.
- If upstream tags a version without releasing files for it, and releases a newer one,
  add the tag to `has_downloads`.
- The list of versions ends at the release that GitHub shows as the latest, which leaves
  out pre-releases. If upstream marks a fix for an older version as the latest, such as
  0.8.4 after 0.9.0, then 0.9.0 is missing from `asdf list all` and `latest` until
  upstream corrects that. `asdf install kube-linter 0.9.0` still works.
- GitHub disables the daily run after 60 days without activity in the repository. To turn
  it on again, open "Daily build" on the Actions page and choose "Enable workflow".

## Releases

[release-please](https://github.com/googleapis/release-please) writes the changelog and
the version from the commit messages, so please use
[Conventional Commits](https://www.conventionalcommits.org), such as
`fix: find the arm64 build`.
