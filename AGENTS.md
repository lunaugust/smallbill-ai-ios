# SmallBill AI agent instructions

SmallBill AI is an offline SwiftUI app for iPhone. Keep the iOS 17 deployment target and Argentine Spanish localization. See [README.md](README.md) for setup and device test flows and [DECISIONS.md](DECISIONS.md) for implementation tradeoffs.

## Code layout

- `Sources/SmallBillCore` contains Foundation-only ledger logic, invoice parsing, model evidence validation, and reminder planning. Keep it buildable and testable on Linux.
- `Sources/SmallBillAI` contains the SwiftUI app, SwiftData storage, document analysis, and notifications.
- `Sources/SmallBillShare` contains the share-sheet extension. It stages original documents in the App Group inbox for review in the main app. Preserve the extension registration and shared App Group when changing packaging or signing.
- Keep user-facing strings in the Spanish localization resource. Preserve Dynamic Type and VoiceOver behavior when editing screens.

## Design reviews

Follow the [Apple Design Skill](.design-rules/SKILL.md) and read the relevant Human Interface Guidelines from `.design-rules/references/hig/` before giving design feedback. The design reference is a Git submodule. If it is missing, initialize it with `git submodule update --init -- .design-rules`.

## Imports and financial data

- Keep document processing on-device. Use Vision and PDFKit as the fallback for unavailable Apple Intelligence or model errors. Gate Foundation Models text input on iOS 26 and image input on iOS 27, with runtime availability checks.
- Require review before saving extracted data. Keep conflicting values and uncorroborated model suggestions unselected. Distinguish the amount payable from the billed total, and the payment deadline from issue, tax authorization, and CESP dates.
- Keep ARS and USD separate and store amounts in integer minor units. Use synthetic fixtures for tests and keep personal documents, OCR text, and signing credentials out of the repository and build logs.

## Verification

- Run `scripts/test-linux.sh` for portable logic changes. Use Swift 6.4.
- For iOS code or packaging changes, use the installed xtool and Darwin SDK. Run `scripts/build-ios.sh` to build and verify `dist/SmallBillAI-unsigned.ipa`. Run `scripts/verify-ipa.sh` to recheck an existing artifact.
- Keep Linux test results, IPA validation, and signed iPhone testing distinct in the handoff. Record device checks only after running them. Use the README checklist for share-sheet transfer, Apple Intelligence and fallback behavior, and persistence.
