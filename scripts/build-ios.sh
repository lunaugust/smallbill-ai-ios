#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

swift --version
xtool --version
swift sdk list
ios_sdk_root="$(swift sdk configure darwin arm64-apple-ios --show-configuration | sed -n 's/^sdkRootPath: //p')"
test -f "$ios_sdk_root/SDKSettings.json"
SMALLBILL_IPHONEOS_SDK="$ios_sdk_root" xtool dev build --configuration release --ipa

mkdir -p dist
staged="$(mktemp dist/.SmallBillAI-unsigned.XXXXXX)"
trap 'rm -f "$staged"' EXIT
cp xtool/SmallBillAI.ipa "$staged"
scripts/verify-ipa.sh "$staged"
chmod 644 "$staged"
mv -f "$staged" dist/SmallBillAI-unsigned.ipa
sha256sum dist/SmallBillAI-unsigned.ipa
