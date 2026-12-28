# Contributing

Issues and pull requests are welcome.

## Tests

The tools for this are in `.tool-versions`:

```shell
for tool in actionlint bats shellcheck shfmt; do asdf plugin add "$tool"; done
asdf install
```

| Command                                 | What it does                                                               |
| --------------------------------------- | -------------------------------------------------------------------------- |
| `scripts/lint.bash`                     | Checks the scripts and workflows. `scripts/format.bash` fixes formatting.  |
| `bats test`                             | Unit tests, without network access.                                        |
| `test/integration.bash 0.6.7 latest`    | Installs these versions with your asdf and runs them. Tests the last commit, in a temporary directory. |
| `scripts/check-upstream.bash`           | Checks that the files of all versions exist upstream.                      |

GitHub Actions runs all of them for every pull request, on Linux and macOS, and the
tests once a day.

## Things to know

- `lib/utils.bash` has all the code. The scripts in `bin/`, which
  [asdf runs](https://asdf-vm.com/plugins/create.html), only call it.
- The scripts have to work with what macOS ships: bash 3.2 and BSD tools. That rules
  out associative arrays, `mapfile`, `sort -V`, `sed -i` and `grep -P`, for example.
- If upstream renames its files or tags, the daily test fails. Add the change to the
  list at the top of `lib/utils.bash` and to `get_download_url`, and test the
  versions on both sides of it in `test/unit.bats` and `.github/workflows/build.yml`.
- If upstream tags a version without releasing it, and releases a newer one, add the
  tag to `has_downloads`.

## Releases

[release-please](https://github.com/googleapis/release-please) writes the changelog and
the version from the commit messages, so please use
[Conventional Commits](https://www.conventionalcommits.org), such as
`fix: find the arm64 build`.
