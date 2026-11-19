# Build report

## SmallBill AI share-sheet action

| Check | Result |
| --- | --- |
| Linux tests | `scripts/test-linux.sh` passed all 20 Swift Testing tests with Swift 6.4.2. The suite covers ARS and USD, conflicting amounts and dates, uncorroborated model evidence, duplicate detection across document types, and a failed original write or ledger commit followed by a successful retry. |
| Unsigned release build | `scripts/build-ios.sh` passed using xtool 1.24.0 and the iPhoneOS 27.2 SDK. |
| Unsigned IPA verification | `scripts/verify-ipa.sh` passed. The archive contains the arm64 iOS 17 app and both extensions with their own registration and linked controller, the one-document image/PDF activation rules, the Action symbol, and shared Spanish resources. All three executables link the iOS 27.2 SDK and have no embedded code signature or provisioning profile. |
| Foundation Models linkage | The app and both extensions weak-link Foundation Models. The app and the Action gate text input on iOS 26 and image input on iOS 27. |

**Artifact** [SmallBillAI-unsigned.ipa](dist/SmallBillAI-unsigned.ipa)  
**SHA-256** `dc9216c39bd8382d197d7d534482e31729dcab2fb94c5fdb1fe9bcc744598201`

## Signed iPhone verification

On iOS 27.2.1, build 3 crashed during first-launch ledger setup when the SwiftData adapter initialized a new record through its property setters. Build 4 initializes the record's backing data directly.

Signed launch of build 4 is pending. The iPhone was visible over USB, and xtool had no authenticated signing session. The [iPhone test checklist](README.md#iphone-test-checklist) covers setup, both share-sheet entry points, airplane-mode saves, cancellation, duplicate imports, draft preservation, migration, reminders, VoiceOver, and Dynamic Type.
