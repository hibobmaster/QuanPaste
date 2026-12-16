#!/bin/bash
# Keep the checksum portable when both release files move to a new directory.
set -euo pipefail
cd "$(dirname "$1")"
dmg=${1##*/}
shasum -a 256 "$dmg" >"$dmg.sha256"
