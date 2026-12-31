#!/usr/bin/env bash
# Unpacks the portrait cutouts into assets/cutouts before a build. They are
# encrypted because their licence for public redistribution is unconfirmed.
# Needs CUTOUTS_KEY (a GitHub Actions secret).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${CUTOUTS_KEY:?CUTOUTS_KEY is required to unpack the portrait cutouts}"
openssl enc -d -aes-256-cbc -pbkdf2 -iter 100000 -md sha256 -pass env:CUTOUTS_KEY \
  -in scripts/cutouts/portraits.tar.enc | tar -xf - -C assets/cutouts
