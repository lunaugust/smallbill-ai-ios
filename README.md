# SmallBill AI

SmallBill AI is a SwiftUI app for iPhone on iOS 17 or later. It tracks bills and paid expenses offline in Argentine Spanish. Import a bill or ticket from the camera, Photos, or Files, then review the suggested fields alongside the original. Inicio shows overdue bills and the next confirmed deadline across both currencies. The month selector under **Resumen del mes** controls paid spending, pending obligations, paid bills, and the category breakdown.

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
3. Launch SmallBill AI once after installing or updating, then wait for **Inicio** to open. The app prepares its shared ledger and verifies any existing records and originals. Until setup finishes, the action shows **Abrí SmallBill AI una vez para habilitar la importación.**

The IPA contains **SmallBillShare** and **SmallBillAction**. Keep both when signing. The app and both extensions need access to the same App Group. iLoader 2.4.1 derives that group from the signed app ID and reuses the main provisioning profile for the extensions. Installation depends on iOS accepting the resulting profiles. [iLoader 2.4.1 signing configuration](https://github.com/nab138/iloader/blob/v2.4.1/src-tauri/src/account.rs)

On macOS, run `xtool dev generate-xcode-project` and open the generated project in Xcode. For a signed device build, configure App Groups for **SmallBillAI**, **SmallBillShare**, and **SmallBillAction** using [Support/AppGroups.entitlements](Support/AppGroups.entitlements). Sign all three with the same team. If the app bundle ID changes, use `group.<containing app bundle ID>` in all three targets.

## Share a screenshot, image, or PDF

Open a locally available document in Files, Photos, a PDF viewer, or the screenshot preview and tap **Compartir**. Share one PDF or image at a time, up to 20 MB. PDFs can have up to 10 pages.

- **Importar en SmallBill** appears in the share sheet’s actions list. Use **Editar acciones** to favorite it. The action processes the document and opens **Revisar datos** in the share sheet. Open **Documento original**, confirm any unresolved values, and choose **Factura**, **Resumen de tarjeta**, or **Ticket**. **Guardar** saves the record and its original and returns you to the source app. **Cancelar** discards the draft. If saving fails, the form keeps your edits so you can retry.
- **SmallBill AI** in the app row stages a document for later. Tap **Listo** and open SmallBill AI. If there is one new pending document, the app opens it for review. Otherwise, choose one in **Documentos compartidos** on **Inicio**. Closing review keeps the pending file. Swipe to delete it or save the reviewed record to remove the inbox copy.

The action stores the bill’s **Recordatorios** preference. SmallBill AI reconciles notifications the next time it becomes active, using the app’s reminder settings and notification permission.

## Credit card statements

Under **Facturas → Agregar factura**, import the statement or choose **Resumen de tarjeta manual**. Review **Saldo en pesos**, **Saldo en dólares**, and the shared **Vencimiento**. Leave a currency empty when nothing is due in it. If the import offers conflicting figures, choose the payable balance from the original or explicitly omit that currency.

Open the saved statement and choose **Pagar pesos**, **Pagar dólares**, or **Pagar ambos**. A combined payment uses one date and creates one linked expense per currency. Paying a single balance leaves the other pending with its reminders. Each payment can be edited or reversed separately. **Inicio** shows the obligations and spending across both currencies.

## USDC for ARS bills

**USDC a convertir** estimates how much USDC to sell for an unpaid peso balance. The app fetches the [ARQ USDC/ARS bid](https://api.arqfinance.com/v1/tickers?currencies=ARS) while an estimate is visible and rounds the result up to two decimal places. Only the currency code goes to ARQ. Bill amounts and documents stay on the iPhone.

For overdue bills, the detail uses a confirmed second amount through its deadline or lets you enter the current payable amount. **Resumen del mes** shows ARS and USDC together. It values the selected month at the displayed ARQ bid, marks conversions with ≈, and lists USD separately. The pending USDC estimate uses the original unpaid peso balances and rounds up. Tap the quote to see its full precision and timestamp. **Cotización anterior** shows the last quote available in the current session if a refresh fails or the quote is over a minute old.

## On-device document analysis

- **iOS 27 with Apple Intelligence available:** Foundation Models analyzes the photo or rendered PDF page alongside text from Vision and the PDF. [Apple’s multimodal prompting documentation](https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting)
- **iOS 26 with Apple Intelligence available:** Foundation Models analyzes the text extracted on the iPhone. Apple Intelligence needs to be enabled and ready on an eligible device. [Apple’s Foundation Models updates](https://developer.apple.com/documentation/Updates/FoundationModels)
- **Other iPhones:** Vision, PDF text extraction, and the local parser are available from iOS 17. This path also handles model errors.

The review screen shows **Análisis local con Apple Intelligence** when the model returns excerpts. Uncorroborated values appear as options under **Revisar**, and conflicting values stay unselected. Compare each suggestion with the original before saving. All document analysis runs locally.

## iPhone test checklist

All documents here are synthetic. Use the [two-page gas PDF](output/pdf/ecogas-prueba.pdf) in Files and the [image fixtures](Fixtures/Device/) in Photos or print them for camera testing. The examples use fixed dates. Set a different date in a test copy of a bill on the device when checking future reminder fire times.

| Flow | Verify |
| --- | --- |
| Inicio and navigation | Start with an empty ledger and import from **Importar tu primera factura**. Confirm the three tabs and open **Ajustes** from the gear on Inicio. With synthetic bills overdue, due today, due later, paid, and undated, check the overdue original total, the featured deadline, up to eight distinct upcoming bills, and the undated disclosure. Change the month and confirm only **Resumen del mes** changes. Verify that deadlines are listed together and that both currency totals are visible. Expand **Gastos por categoría**, then mark the featured bill paid and verify it leaves the list and contributes to paid spending exactly once when included. |
| Gas bill | From **Inicio**, tap **Importar documento**, then choose the two-page PDF from Files. Verify that review opens automatically as a factura and that **Documento original** opens. Review Ecogas, Suministros, ARS 29.169,65, first due 24/11/2026 and second due 03/12/2026 for ARS 30.250,00. Verify the issue date is 12/11/2026. Tap **Guardar** and verify the invoice is pending. |
| Other utilities | Use `epec.png` for a single deadline, `agua.png` for an invoice without a due date, `internet.png` for USD and an unknown second amount, and `metrogas.png` for conflicting totals. Check that the amount conflicts and missing dates require review. |
| Direct share action | Before first launch, choose **Importar en SmallBill** and verify the setup message. Launch the app once. Close it, switch to airplane mode, and share the two-page synthetic PDF from Files and a receipt image from Photos. Verify the action name and icon, try favoriting it, then review and edit both documents. Save and confirm you return to the source app. Open SmallBill AI and verify exactly one record per document, the edited values, and a readable original for each. |
| Action cancellation, duplicates, and drafts | Cancel review and verify that no record was created. Try saving with invalid data, correct it, and retry. Reimport each saved original, including with the other document type, and verify it leaves one record. Start an in-app draft, switch to the source app to save a different document with the action, then return. Verify the draft still has its edits and the new record appears in the ledger. |
| Upgrade migration | Install the previous signed build and populate it with synthetic bills and receipts, originals, and a custom category. Upgrade in place using the same signing identity and App Group. Open the app and verify the records, settings, and originals after relaunch. Save a new record with the action and verify the previous records are still present. |
| Shared inbox | Choose **SmallBill AI** in the app row or under More. Verify the app opens the pending document on foreground, cancel keeps it, and save clears the pending copy. Repeat with an existing draft open and verify the draft stays open. |
| Apple Intelligence | With the model ready, share a bill and confirm the review screen shows **Análisis local con Apple Intelligence**. Check that a tax authorization date such as CESP does not populate the payment deadline. Repeat with Apple Intelligence disabled and confirm review still opens. |
| Card statement | Create a synthetic statement with ARS 120.000 and USD 35 due together. Import it through **Importar en SmallBill**, confirm both balances, and save. Pay the pesos, relaunch, and verify only dollars remain pending. Edit or reverse the peso payment and check **Inicio** and **Gastos** with both currencies visible. Use **Pagar ambos** with both pending and verify one expense per currency with the same date. Check the review and payment controls with VoiceOver and large Dynamic Type. |
| Receipts | Scan `supermercado.png` and `cafeteria.png`. Try importing from **Inicio** and from **Gastos**. Check purchase date and amount review, change the document type and back before editing, then save each as a paid expense. |
| Manual entry and retention | Create and edit manual bills, expenses, and a custom category. Relaunch. In **Gastos → Filtros**, combine month, category, and currency. Check the selections above the results, search, and use **Quitar filtros** to reset. Verify ARS and USD totals separately. |
| Duplicate import | Reimport the exact gas PDF. The duplicate prompt offers to open the existing bill. Cancel and verify only one bill exists. |
| Permissions and reminders | Test permission deferred, allowed, denied, and revoked after authorization. Use a future first deadline and eligible local times, including today and tomorrow. Save a bill with the action and verify notification reconciliation after the app becomes active. Verify that the notification shows the provider, unpaid amounts with currency codes, and the first due date. Edit the provider or pay one currency before delivery and verify the pending reminder updates. Check the default 3/1/0 offsets, past-time skipping, due-date edits, foreground/background delivery, and opening the relevant bill from a notification. |
| Payment | Mark the bill paid with a chosen date. Verify the linked expense appears once and reminders are canceled. Relaunch, edit the payment, revert to pending, then verify both delete options. |
| USDC estimate | Compare a pending ARS bill with ARQ’s sell-USDC calculator. Change the peso amount during payment, change the month on Inicio, and pay only the ARS portion of a mixed statement. Check the quote time after foregrounding. In airplane mode check **Cotización anterior** after a successful fetch, then relaunch and check **Cotización no disponible**. Restore connectivity and tap **Actualizar**. Check the amount and controls with VoiceOver and large Dynamic Type. |
| Offline and errors | Repeat manual entry, OCR, save, and reminders in airplane mode with locally available documents. Try a corrupt PDF, a password-protected PDF, and an oversized file. Check the manual fallback with camera access denied. |
| Display and deletion | On iOS 26 or later, scroll through the native glass bars and check the import button. Repeat navigation on iOS 17. In both the app and the share action, verify light and dark appearances, the smallest supported width, VoiceOver reading order, the largest Dynamic Type size, Increase Contrast, Reduce Transparency, and Reduce Motion. Use **Inicio → Ajustes → Borrar todos los datos** and verify the ledger, documents, and reminders are cleared. |

## Source layout

- `Sources/SmallBillCore` contains Foundation-only models, parsing, categorization, reporting, and reminder planning.
- `Sources/SmallBillAI` contains the main app, including camera capture, navigation, and local notifications.
- `Sources/SmallBillImport` shares extraction, attachment reading, review, Spanish localization, and the shared ledger repository.
- `Sources/SmallBillAction` contains the iOS Action extension for review and save in the share sheet.
- `Sources/SmallBillShare` contains the iOS Share extension. It copies the original to the local App Group inbox for the app to process.
- `Tests/SmallBillCoreTests` contains Swift Testing coverage runnable on Linux.
- [Implementation decisions](DECISIONS.md) describes ledger storage, document handling, and reminders.
