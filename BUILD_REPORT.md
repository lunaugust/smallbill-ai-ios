# Build report

## SmallBill AI 1.1 verified on Linux

| Check | Result |
| --- | --- |
| `swift --version` and `swift package --version` | Both reported 6.4.2 on x86_64 Linux. |
| `swift sdk list` | Reported `darwin`. The iPhone cross-compile used iPhoneOS 27.2 SDK headers and libraries, targeting `arm64-apple-ios17.0`. |
| `scripts/test-linux.sh` | Passed 14 Swift Testing tests. Coverage includes temporary share inbox recovery, cleanup, file size limits, and the combined utility deadline and dot-decimal amount line. |
| `xtool --version` and `xtool dev build --help` | Reported xtool 1.24.0. Build help lists `--ipa` and `--sign` separately. |
| `scripts/build-ios.sh` | Release cross-build and IPA packaging passed via `xtool dev build --configuration release --ipa`. |
| `scripts/verify-ipa.sh` | Checked archive integrity, iPhone-only bundle metadata, arm64 iOS 17 Mach-O executables, Spanish localization, camera permission, the embedded Share extension registration and Objective-C controller, and absence of code signatures and embedded profiles. |
| `xtool devices --usb --no-wait` | Completed without listing an iPhone. |

**Artifact** [SmallBillAI-unsigned.ipa](dist/SmallBillAI-unsigned.ipa)  
**SHA-256** `f8440bd764bdfb08490162cd4a5213f2fea497aef2148426e8dc8ede8eec122b`

The initial build stopped because this Linux SDK could not expand SwiftData's `@Model` macro. The release uses the explicit SwiftData model documented in [DECISIONS.md](DECISIONS.md).

## Device handoff

Use the [iLoader installation instructions and test checklist](README.md#install-with-iloader) to sign and install the IPA on your iPhone. Installation, launch, SwiftData relaunch, camera/Photos/Files OCR, Share extension activation and App Group transfer, VoiceOver, and notification permission, delivery, cancellation, and navigation have not been verified on-device. No Xcode, Simulator, or Apple signing checks ran. The built-in reminder queue holds up to 48 future requests and refreshes when the app returns to the foreground. iOS controls delivery.
