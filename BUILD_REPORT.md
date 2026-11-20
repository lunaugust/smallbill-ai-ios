# Build report

## Credit card statements in ARS and USD

| Check | Result |
| --- | --- |
| Linux tests | All 27 tests passed with Swift 6.4.2 using `scripts/test-linux.sh`. The card statement cases cover import evidence, separate and combined payments, atomic retries, per-currency reports, reminders, and reading a version 1 snapshot. |
| Unsigned iOS build | `scripts/build-ios.sh` passed with xtool 1.24.0 and the iPhoneOS 27.2 SDK. `scripts/verify-ipa.sh` independently verified the published arm64 iOS 17 IPA, Spanish resources, and both embedded extensions. |
| Signed iPhone testing | Pending. The connected device requires a signed installation. xtool is logged out. |

**Artifact** [SmallBillAI-unsigned.ipa](dist/SmallBillAI-unsigned.ipa)

**SHA-256** `175444171f7ca68186bc762a02c884e471a2320203d5d2e33220fad188eb8995`

## Previous share-sheet action build

| Check | Result |
| --- | --- |
| Linux tests | `scripts/test-linux.sh` passed 21 tests with Swift 6.4.2, including first snapshot creation and reopening a saved ledger. With the system SQLite headers and module enabled, all 22 tests passed, including recovery of a committed legacy record from the SQLite write-ahead log. |
| Unsigned release build | `scripts/build-ios.sh` passed using xtool 1.24.0 and the iPhoneOS 27.2 SDK. |
| Unsigned IPA verification | `scripts/verify-ipa.sh` passed. The archive contains the arm64 iOS 17 app and both extensions with their own registration and linked controller, the one-document image/PDF activation rules, the Action symbol, and shared Spanish resources. All three executables link the iOS 27.2 SDK and have no embedded code signature or provisioning profile. |
| SwiftData linkage | Verified that all three executables omit SwiftData. The migration uses SQLite to read old stores. |
| Foundation Models linkage | The app and both extensions weak-link Foundation Models. The app and the Action gate text input on iOS 26 and image input on iOS 27. |

**Previous SHA-256** `16ffea7e4df13062e01e4e55562a6c974fb334bff786a0aab3170e57c8443943`

## Signed iPhone verification

Builds 3 and 4 crashed on iOS 27.2.1 during first-launch ledger setup. Build 5 replaces the hand-written SwiftData adapter with an atomic JSON snapshot, with read-only migration from old SQLite stores.

Signed launch of build 5 is pending. The affected iPhone is visible over USB and xtool has no authenticated signing session. The [iPhone test checklist](README.md#iphone-test-checklist) covers setup, both share-sheet entry points, airplane-mode saves, cancellation, duplicate imports, draft preservation, migration, reminders, VoiceOver, and Dynamic Type.
