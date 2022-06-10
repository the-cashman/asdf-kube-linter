# Contributing

Testing Locally:

```shell
asdf plugin test <plugin-name> <plugin-url> [--asdf-tool-version <version>] [--asdf-plugin-gitref <git-ref>] [test-command*]

#
asdf plugin test kube-linter https://github.com/the-cashman/asdf-kube-linter.git "kube-linter --help"
```

Tests are automatically run in GitHub Actions on push and PR.
