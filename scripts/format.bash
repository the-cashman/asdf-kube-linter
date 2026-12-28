#!/usr/bin/env bash
# Formats all scripts.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

shfmt -i 2 -ci -sr -w .
