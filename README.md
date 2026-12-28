# asdf-kube-linter [![Build](https://github.com/the-cashman/asdf-kube-linter/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/the-cashman/asdf-kube-linter/actions/workflows/build.yml) [![Lint](https://github.com/the-cashman/asdf-kube-linter/actions/workflows/lint.yml/badge.svg?branch=main)](https://github.com/the-cashman/asdf-kube-linter/actions/workflows/lint.yml)

[KubeLinter](https://docs.kubelinter.io) plugin for the
[asdf version manager](https://asdf-vm.com). It installs the executables that
[stackrox/kube-linter](https://github.com/stackrox/kube-linter/releases) releases.

## Install

You need `bash`, `curl`, `git` and `tar`. macOS and most Linux distributions come
with everything else the plugin uses.

```shell
asdf plugin add kube-linter https://github.com/the-cashman/asdf-kube-linter.git

asdf list all kube-linter         # show the versions that can be installed
asdf install kube-linter latest
asdf set --home kube-linter latest # before asdf 0.16: asdf global kube-linter latest

kube-linter version
```

See the [asdf documentation](https://asdf-vm.com/guide/getting-started.html) for
more about installing and choosing versions.

## Supported platforms and versions

|       | x86_64          | arm64                                                 |
| ----- | --------------- | ----------------------------------------------------- |
| Linux | 0.0.2 and newer | 0.6.8 and newer                                       |
| macOS | 0.0.2 and newer | 0.6.8 and newer, older versions if Rosetta 2 is there |

On Linux arm64, `asdf list all kube-linter` only shows the versions that have a build for
it.

## Verification

All downloads come from KubeLinter's GitHub releases over HTTPS. Upstream publishes
no checksum files, but from 0.8.1 on, every executable has a
[sigstore](https://www.sigstore.dev) bundle that contains its SHA-256. The plugin
compares the two, and installs nothing if they differ or if the bundle is missing. It
doesn't check the signature in the bundle. Older versions have nothing to compare with,
and the plugin says so.

Before anything is installed, the plugin also runs `kube-linter version` to make sure
that the executable works on your machine.

## Troubleshooting

- **A version is missing from `asdf list all kube-linter`.** Upstream has tags that
  never got a release with files, such as 0.7.7 to 0.7.21, 0.8.0 and 0.8.2. The plugin
  leaves them out, and also pre-releases and new versions whose files aren't there yet.
  If the version has files on the
  [releases page](https://github.com/stackrox/kube-linter/releases), update the plugin
  with `asdf plugin update kube-linter`.
- **"has no Apple Silicon build".** Install 0.6.8 or newer, or install Rosetta 2 with
  `softwareupdate --install-rosetta`.
- **Downloads fail behind a proxy.** The plugin uses `curl` and `git`, which read the
  `https_proxy` environment variable.
- **`GITHUB_API_TOKEN`** isn't needed. The plugin doesn't use the GitHub API, so its
  rate limit doesn't apply, and it never sends the token anywhere.

If something else goes wrong, please
[open an issue](https://github.com/the-cashman/asdf-kube-linter/issues/new/choose).

## Contributing

See the [contributing guide](CONTRIBUTING.md). Thanks to
[everyone who contributed](https://github.com/the-cashman/asdf-kube-linter/graphs/contributors).

## License

[Apache License 2.0](LICENSE) © [The Cashman](https://github.com/the-cashman/)
