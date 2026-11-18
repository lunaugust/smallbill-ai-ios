#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

swift --version
xtool --version
swift sdk list
xtool dev build --configuration release --ipa

mkdir -p dist
staged="$(mktemp dist/.SmallBillAI-unsigned.XXXXXX)"
trap 'rm -f "$staged"' EXIT
cp xtool/SmallBillAI.ipa "$staged"
scripts/verify-ipa.sh "$staged"
chmod 644 "$staged"
mv -f "$staged" dist/SmallBillAI-unsigned.ipa
sha256sum dist/SmallBillAI-unsigned.ipa
