#!/usr/bin/env bash
# Builds the app with no portrait cutouts, for public store releases while
# Parliament's permission for them is unconfirmed. Members then get the plain
# round portrait. Run instead of unpack-cutouts.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
find assets/cutouts -name '*.webp' -delete
printf '{"members":{}}\n' > assets/cutouts/index.json
echo "Portrait cutouts removed from this build."
