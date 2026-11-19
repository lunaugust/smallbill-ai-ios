# SmallBill AI

SmallBill AI is an offline SwiftUI app for iPhone on iOS 17 or later. It tracks bills and paid expenses in Argentine Spanish. Import a bill or ticket from the camera, Photos, or Files, then review the suggested fields alongside the original. Inicio shows overdue bills and the next confirmed deadline for the selected currency. The month selector under **Resumen del mes** controls paid spending, pending obligations, paid bills, and the category breakdown.

## Build on Linux

Install [Swift 6.4](https://www.swift.org/install/) and [xtool with its Darwin SDK](https://github.com/xtool-org/xtool/blob/main/Documentation/xtool.docc/Installation-Linux.md). Python 3 is used for IPA validation. This workspace used Swift and SwiftPM 6.4.2, xtool 1.24.0, and the installed iPhoneOS 27.2 SDK. The package has no third-party Swift dependencies.

```bash
swift --version
swift package --version
swift sdk list
xtool --help
xtool dev --help
xtool dev build --help
scripts/test-linux.sh
scripts/build-ios.sh
scripts/verify-ipa.sh
```

`scripts/build-ios.sh` runs `xtool dev build --configuration release --ipa`. It verifies `xtool/SmallBillAI.ipa` before publishing it to `dist/SmallBillAI-unsigned.ipa` and printing its SHA-256. See [Build report](BUILD_REPORT.md) for the recorded results.

## Install with iLoader

1. Open [official iLoader](https://iloader.app/). On Linux it uses `usbmuxd`. Connect and unlock your iPhone, then accept the trust prompt if shown.
2. Select your iPhone and choose the option to install an IPA. Select `dist/SmallBillAI-unsigned.ipa` and complete iLoader's Apple account signing and provisioning flow. Enable Developer Mode on the phone if prompted.
3. Launch SmallBill AI on the iPhone. The included IPA is the unsigned transfer artifact. Launch and persistence depend on completing the device signing and installation steps.

The IPA includes the **SmallBillShare** extension. Keep it when signing. The app and extension need access to the same App Group for document transfer. iLoader 2.4.1 derives that group from the signed app ID and reuses the main provisioning profile for the extension. Actual installation depends on iOS accepting the resulting profiles. [iLoader 2.4.1 signing configuration](https://github.com/nab138/iloader/blob/v2.4.1/src-tauri/src/account.rs)

On macOS, run `xtool dev generate-xcode-project` and open the generated project in Xcode. For a signed device build, configure App Groups for both `SmallBillAI` and `SmallBillShare` using [Support/AppGroups.entitlements](Support/AppGroups.entitlements), and sign both targets with the same team. If the containing app's bundle ID changes, use `group.<containing app bundle ID>` in both targets. No Xcode checks ran in this Linux build.

## Share a screenshot, image, or PDF

1. Open the document in Files, Photos, a PDF viewer, or the iPhone screenshot preview and tap **Share**. Choose **SmallBill AI** in the app row, or look under **More**.
2. SmallBill AI prepares the document as soon as you select it in the Share sheet. When it’s ready, tap **Listo** and open the app. If there is one newly shared document, it opens for processing. If there are several, choose one in **Documentos compartidos**.
3. Review opens automatically after processing. Check the fields and open **Documento original** to compare. Change **Tipo de documento** if needed, then tap **Guardar** to confirm the reviewed data.

Share one file at a time, up to 20 MB. The 10-page PDF import limit also applies. Closing review keeps the file in **Documentos compartidos**, accessible from the counted inbox row on **Inicio**. Swipe a file to delete it. Saving a reviewed record removes its temporary inbox copy.

## On-device document analysis

- **iOS 27 with Apple Intelligence available:** Foundation Models analyzes the photo or rendered PDF page alongside text from Vision and the PDF. [Apple’s multimodal prompting documentation](https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting)
- **iOS 26 with Apple Intelligence available:** Foundation Models analyzes the text extracted on the iPhone. Apple Intelligence needs to be enabled and ready on an eligible device. [Apple’s Foundation Models updates](https://developer.apple.com/documentation/Updates/FoundationModels)
- **Other iPhones:** Vision, PDF text extraction, and the local parser are available from iOS 17. This path also handles model errors.

The review screen shows **Análisis local con Apple Intelligence** when the model returns excerpts. Uncorroborated values appear as options under **Revisar**, and conflicting values stay unselected. Compare each suggestion with the original before saving. All document analysis runs locally.

## iPhone test checklist

All documents here are synthetic. Use the [two-page gas PDF](output/pdf/ecogas-prueba.pdf) in Files and the [image fixtures](Fixtures/Device/) in Photos or print them for camera testing. The examples use fixed dates. Set a different date in a test copy of a bill on the device when checking future reminder fire times.

| Flow | Verify |
| --- | --- |
| Inicio and navigation | Start with an empty ledger and import from **Importar tu primera factura**. Confirm the three tabs and open **Ajustes** from the gear on Inicio. With synthetic bills overdue, due today, due later, paid, and undated, check the overdue original total, the featured deadline, up to eight distinct upcoming bills, and the undated disclosure. Change the month and confirm only **Resumen del mes** changes. Switch currency and verify both deadlines and totals. Expand **Gastos por categoría**, then mark the featured bill paid and verify it leaves the list and contributes to paid spending exactly once when included. |
| Gas bill | From **Inicio**, tap **Importar documento**, then choose the two-page PDF from Files. Verify that review opens automatically as a factura and that **Documento original** opens. Review Ecogas, Suministros, ARS 29.169,65, first due 24/11/2026 and second due 03/12/2026 for ARS 30.250,00. Verify the issue date is 12/11/2026. Tap **Guardar** and verify the invoice is pending. |
| Other utilities | Use `epec.png` for a single deadline, `agua.png` for an invoice without a due date, `internet.png` for USD and an unknown second amount, and `metrogas.png` for conflicting totals. Check that the amount conflicts and missing dates require review. |
| Share sheet | Share the two-page synthetic PDF from Files and a screenshot or image from Photos. Confirm SmallBill AI appears in the apps row or under More. Verify the app opens the document on foreground, OCR runs, cancel keeps the pending copy, save clears it, and reopening the stored original works. Test once with the app closed and once with an existing draft open. |
| Apple Intelligence | With the model ready, share a bill and confirm the review screen shows **Análisis local con Apple Intelligence**. Check that a tax authorization date such as CESP does not populate the payment deadline. Repeat with Apple Intelligence disabled and confirm review still opens. |
| Receipts | Scan `supermercado.png` and `cafeteria.png`. Try importing from **Inicio** and from **Gastos**. Check purchase date and amount review, change the document type and back before editing, then save each as a paid expense. |
| Manual entry and retention | Create and edit manual bills, expenses, and a custom category. Relaunch. In **Gastos → Filtros**, combine month, category, and currency. Check the selections above the results, search, and use **Quitar filtros** to reset. Verify ARS and USD totals separately. |
| Duplicate import | Reimport the exact gas PDF. The duplicate prompt offers to open the existing bill. Cancel and verify only one bill exists. |
| Permissions and reminders | Test permission deferred, allowed, denied, and revoked after authorization. Use a future first deadline and eligible local times, including today and tomorrow. Check the default 3/1/0 offsets, past-time skipping, due-date edits, foreground/background delivery, and opening the relevant bill from a notification. |
| Payment | Mark the bill paid with a chosen date. Verify the linked expense appears once and reminders are canceled. Relaunch, edit the payment, revert to pending, then verify both delete options. |
| Offline and errors | Repeat manual entry, OCR, save, and reminders in airplane mode with locally available documents. Try a corrupt PDF, a password-protected PDF, and an oversized file. Check the manual fallback with camera access denied. |
| Display and deletion | On iOS 26 or later, scroll through the native glass bars and check the import button. Repeat navigation on iOS 17. Verify light and dark appearances, the smallest supported width, VoiceOver reading order, the largest Dynamic Type size, Increase Contrast, Reduce Transparency, and Reduce Motion. Use **Inicio → Ajustes → Borrar todos los datos** and verify the ledger, documents, and reminders are cleared. |

## Source layout

- `Sources/SmallBillCore` contains Foundation-only models, parsing, categorization, reporting, and reminder planning.
- `Sources/SmallBillAI` contains SwiftUI screens, SwiftData persistence, Vision, PDFKit and Foundation Models extraction, and local notifications.
- `Sources/SmallBillShare` contains the iOS Share extension. It copies the original to the local App Group inbox for the app to process.
- `Tests/SmallBillCoreTests` contains Swift Testing coverage runnable on Linux.
- [Implementation decisions](DECISIONS.md) describes the SwiftData model and document and reminder behavior.
