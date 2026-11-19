# Build report

## SmallBill AI 1.2 Liquid Glass redesign

| Check | Result |
| --- | --- |
| `swift --version` and `swift package --version` | Both reported 6.4.2 on x86_64 Linux. |
| `swift sdk list` | Reported `darwin`. The iPhone cross-compile used iPhoneOS 27.2 SDK headers and libraries, targeting `arm64-apple-ios17.0`. |
| `scripts/test-linux.sh` | Passed all 18 Swift Testing tests, including deadline ordering across months, ARS and USD isolation, and movement of a paid bill into monthly spending. |
| `xtool --version` and `xtool dev build --help` | Reported xtool 1.24.0. Build help lists `--ipa` and `--sign` separately. |
| `scripts/build-ios.sh` | Release cross-build and IPA packaging passed via `xtool dev build --configuration release --ipa`. |
| `scripts/verify-ipa.sh` | Checked archive integrity, iPhone-only bundle metadata, arm64 executables with iOS 17 minimum and iOS 27.2 linked SDK, Spanish localization in the app and extension, camera permission, the embedded Share extension registration and Objective-C controller, and absence of code signatures and embedded profiles. |
| Foundation Models linkage | Verified an optional Mach-O load of Foundation Models in the containing app. The Share extension does not link it. |
| `xtool devices --usb --no-wait` | Detected a connected iPhone. xtool had no authenticated signing session. |

**Artifact** [SmallBillAI-unsigned.ipa](dist/SmallBillAI-unsigned.ipa)  
**SHA-256** `4428677c8f5c93a4bee873e9250392868895f0053b564a7bebffa625bc89a75e`

The Linux build passes the installed Darwin SDK path to Clang at link time. Both binaries record that SDK in their load commands, which allows the system to select the modern appearance on supported iPhones.

## Device handoff

Use the [iLoader installation instructions and test checklist](README.md#install-with-iloader) to sign and install the IPA on your iPhone. Liquid Glass appearance, the iOS 17 fallback, installation, launch, SwiftData relaunch, camera/Photos/Files OCR, Foundation Models inference on eligible hardware, Share extension activation and App Group transfer, VoiceOver, and notification permission, delivery, cancellation, and navigation have not been verified on-device. No Xcode, Simulator, or Apple signing checks ran. The built-in reminder queue holds up to 48 future requests and refreshes when the app returns to the foreground. iOS controls delivery.
