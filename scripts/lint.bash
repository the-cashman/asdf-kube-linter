#!/usr/bin/env bash
# Checks all scripts and workflows. Run scripts/format.bash to fix formatting.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# bash 3.2 has no mapfile.
files=()
while IFS= read -r file; do
  files+=("$file")
done < <(shfmt -f .)

shellcheck --external-sources --source-path=SCRIPTDIR "${files[@]}"
shfmt -i 2 -ci -sr -d .
actionlint
