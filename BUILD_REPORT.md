# Build report

## SmallBill AI 1.2 verified on Linux

| Check | Result |
| --- | --- |
| `swift --version` and `swift package --version` | Both reported 6.4.2 on x86_64 Linux. |
| `swift sdk list` | Reported `darwin`. The iPhone cross-compile used iPhoneOS 27.2 SDK headers and libraries, targeting `arm64-apple-ios17.0`. |
| `scripts/test-linux.sh` | Passed 17 Swift Testing tests. New coverage checks the EPEC footer, payable amount versus billed total, CESP date exclusion, and review of uncorroborated or conflicting model evidence. |
| `xtool --version` and `xtool dev build --help` | Reported xtool 1.24.0. Build help lists `--ipa` and `--sign` separately. |
| `scripts/build-ios.sh` | Release cross-build and IPA packaging passed via `xtool dev build --configuration release --ipa`. |
| `scripts/verify-ipa.sh` | Checked archive integrity, iPhone-only bundle metadata, arm64 iOS 17 Mach-O executables, Spanish localization, camera permission, the embedded Share extension registration and Objective-C controller, and absence of code signatures and embedded profiles. |
| Foundation Models linkage | Verified an optional Mach-O load of Foundation Models in the containing app. The Share extension does not link it. |
| `xtool devices --usb --no-wait` | Detected a connected iPhone. No signing or installation was performed. |

**Artifact** [SmallBillAI-unsigned.ipa](dist/SmallBillAI-unsigned.ipa)  
**SHA-256** `59413ebedc5e830d0a220b6624a727bc42d0741838879c8cef482143ae9bfa48`

The initial build stopped because this Linux SDK could not expand SwiftData's `@Model` macro. The release uses the explicit SwiftData model documented in [DECISIONS.md](DECISIONS.md).

## Device handoff

Use the [iLoader installation instructions and test checklist](README.md#install-with-iloader) to sign and install the IPA on your iPhone. Installation, launch, SwiftData relaunch, camera/Photos/Files OCR, Foundation Models inference on eligible hardware, Share extension activation and App Group transfer, VoiceOver, and notification permission, delivery, cancellation, and navigation have not been verified on-device. No Xcode, Simulator, or Apple signing checks ran. The built-in reminder queue holds up to 48 future requests and refreshes when the app returns to the foreground. iOS controls delivery.
