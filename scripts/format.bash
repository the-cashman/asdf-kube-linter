#!/usr/bin/env bash
# Formats all scripts. The style is in .editorconfig.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

shfmt --write .
