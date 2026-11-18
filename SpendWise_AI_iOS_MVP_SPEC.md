# SmallBill AI — iOS MVP Product & Engineering Specification

> **Status:** Implementation-ready specification for an AI coding agent  
> **Version:** 1.0 — 2026-11-18  
> **Product:** SmallBill AI (working name)  
> **Platform:** **iPhone only** for MVP; no Android, iPad-specific experience, web app, or backend.  
> **Primary market:** Argentina, with Spanish (`es-AR`) as the initial UI language and ARS as the initial default currency. Design for later English/locales and USD support.

## 0. Coding-agent operating instructions (read first)

**The owner's exact environment instruction (preserve as a requirement):**

> Build the app with **Swift and SwiftUI**. On Linux, use **Swift 6.4**, **Swift Package Manager** for dependencies and `swift test`, and **xtool** with an installed **iOS SDK** to build an unsigned iPhone IPA. I’ll install the IPA with **iLoader** and test it on my iPhone. Use **Xcode on macOS** for Simulator, Xcode scheme checks, and Apple signing or App Store submission.

**Agent execution rules:**

1. **Implement working code**, not just mockups, architecture diagrams, or TODOs. Follow the scope and acceptance criteria below. Work incrementally; keep the app launchable after each milestone.
2. Primary development environment is **Ubuntu/Linux**, **Swift 6.4**. Use **SwiftPM** and the project's xtool configuration. Avoid depending on a Mac for routine coding. Do not silently change the platform, language, or build toolchain.
3. Separate **portable, Foundation-only domain logic** (parse, validate, categorize, analyze, plan reminders) from **Apple-only iOS integrations** (SwiftUI, Vision, PDFKit, SwiftData, Photos/Camera, UserNotifications). Run `swift test` on Linux for the portable package. **Do not expect a native Linux Swift toolchain to compile SwiftUI/Vision/SwiftData without the Darwin/iOS SDK and cross-build configuration.**
4. Use the installed iOS SDK and **xtool** to cross-build the iOS application. Confirm the currently installed `xtool --help` and `xtool dev --help` / related subcommands before choosing build or IPA-export commands; **do not invent CLI flags**. Keep a reproducible `scripts/build-ios.sh` with the verified steps and documented output path.
5. Deliver an **unsigned `.ipa`** if the toolchain supports that export. **An unsigned IPA cannot normally run on a stock iPhone as-is**: the owner's **iLoader** flow must sign/provision it for installation, or a suitable signing workflow must be used. Record exactly what was built, whether signed/unsigned, and what remains for installation. iLoader is not itself a guarantee that every IPA is compatible.
6. Use Xcode on macOS **when available** for Simulator tests, scheme/build checks, signing, TestFlight, and App Store submission. Do not claim that any Xcode/Simulator verification took place if it was not run.
7. Prefer Apple native frameworks. **No cloud AI, analytics SDK, bank integration, advertising SDK, account login, or always-on backend** for MVP. No network transmission of receipt or financial data.
8. Do not ask the product owner to decide minor details already established here. Make reasonable implementation decisions; document any substantial deviations in `DECISIONS.md`. If blocked by missing SDK, tool, hardware, signing, or permissions, complete testable modules and document the exact blocker and attempted commands without claiming success.
9. **Never create invented payment deadlines or amounts.** Extraction suggests fields; the person verifies them before a bill is saved or notifications are scheduled. Keep billing date, purchase date, payment date, and due date distinct.
10. Keep repository secure: no real invoices, personal financial data, device UDIDs, certificates, credentials, private account references, or provisioning files committed. Use synthetic fixtures.

## 1. Problem and product vision

The owner currently maintains a **monthly expenses spreadsheet manually**. A provided screenshot shows these practical columns:

| Spreadsheet column | Meaning | App equivalent |
|---|---|---|
| `Categoria` | Expenses grouped into Supplies/Utilities, Housing, Credit Card, Health, Monotributo, Administrative, Other | `Category` |
| `Gastos` | Amount in Argentine pesos | `Money` / ARS transaction or bill amount |
| `Gastos USD` | Amount in USD | `Money` / USD transaction or bill amount |
| `Detalle` | Provider/merchant or free-form description | `payeeName`, `notes` |
| `Estado` | `Pagado` or `Adeudado` | `Bill.status` (`unpaid` / `paid`) and associated `Expense` |
| `Fecha` | Date assigned to that spreadsheet row | `transactionDate` on expenses; **not automatically an invoice due date** |
| Checkbox | Manual paid tracking | Mark bill paid/unpaid action |
| `Datos` | Free-form reference/account information | Optional local `reference` / notes; do not expose in notifications |

The spreadsheet also shows monthly totals, paid amounts, unpaid amounts, and a category pie chart. Existing numbers and account identifiers are **personal reference data, not seed data or automatic truths**. The screenshot is **not a gas invoice** and does **not** establish any real gas due date.

**Product promise:** "Scan a receipt or utility bill, keep your spending organized, and never miss a known payment date—privately on your iPhone."

**Primary success path:**

1. User opens SmallBill AI and selects **Import bill**.
2. User takes a photograph of a gas/electricity/water/internet invoice or imports a PDF/image from Files/Photos.
3. Local text extraction finds merchant/provider, amount, due date, possible second due date, and reference numbers.
4. User sees the original invoice side-by-side or alongside editable extracted fields, confirms/corrects them, and saves.
5. The app lists the bill as **Pending**, shows a due-date countdown/overdue state, and schedules permitted **local** reminders.
6. After paying, user marks **Paid**, chooses/accepts payment date, and the app records one linked expense and cancels pending reminders.
7. Dashboard reflects actual paid expenses and separately shows obligations that are still due.

**Secondary path:** scan a shopping receipt and save it as an immediately paid expense, categorizing automatically with an editable suggestion.

## 2. Scope and release decisions

### P0 — must ship in iOS MVP

- SwiftUI iPhone app with tabs: **Inicio (Home)**, **Facturas (Bills)**, **Gastos (Expenses)**, **Ajustes (Settings)**.
- Manual expense CRUD, manual bill CRUD, custom/selectable categories, list/search/filter views.
- Import bill/receipt from **camera**, **Photos**, and **Files**, supporting JPEG/PNG/HEIC and local PDFs. Provide useful errors for unsupported/corrupt/encrypted documents.
- On-device OCR of images and PDFs; deterministic field extraction, including Argentine dates/currency formats. Confidence indication and **mandatory review** prior to saving extracted bill/receipt values.
- Gas bill flow as a first-class scenario; generalize to electricity, water, internet, health insurance, rent, and other invoices.
- Bills have **unpaid/paid** status; **overdue** is computed from an unpaid bill's confirmed date, not stored as a mutually exclusive status.
- **Local notifications** for confirmed due dates, default reminders at **3 days before, 1 day before, and the due date** at **09:00 local time**. Configurable on/off, time, and offsets. Permission denial must not block bill saving.
- Pay/unpay workflow with **idempotent expense creation**, preventing double-counting.
- Category suggestions from recognized merchants/keywords and corrections; works completely offline without an LLM.
- Dashboard for calendar-month **paid spending**, **upcoming unpaid amounts**, **overdue bills**, and **paid vs unpaid obligations**; category chart (Swift Charts or pure SwiftUI) for paid expenses. Filter totals by currency; never silently sum ARS and USD.
- Local persistence with SwiftData; attachment references in private app storage; edit/delete flows; app survives relaunch.
- UI in Spanish (Argentina), accessible currency/date formatting, basic privacy information, permission settings, and ability to delete all local app data.
- Portable domain package with Linux `swift test`; iOS package build using xtool, with reproducible commands and an IPA artifact if environment permits.

### P1 — after MVP, not blockers

- Detect recurring expenses/subscriptions, recurring bill templates, budget limits, monthly insights, CSV import/export and spreadsheet migration.
- AI-assisted structured extraction and summaries via **Apple Foundation Models** on eligible devices (availability-gated, optional enhancement). Baseline must work without it.
- Richer transaction matching, merchant-learning beyond deterministic alias/rule storage, PDF sharing extension.

### P2 / explicitly out of scope

- Natural-language "Ask my expenses" chatbot, external LLM service, open banking, account sync, automatic Gmail/mailbox reads, SMS scraping, iCloud sync, multiple household members, shared accounts, exchange-rate fetching, automatic bill payment, App Store subscriptions, cloud backup, Android, and server push.
- Automatic detection of a **new** utility bill without importing it. Never assume the new monthly due date equals the previous month's due date.

### Release defaults and decisions

| Concern | MVP choice |
|---|---|
| Minimum iOS | **iOS 17+** (SwiftData compatible); confirm actual API and build support on target device |
| Language | Spanish `es-AR` UI; use localization resources, not hardcoded strings throughout |
| Default currency | ARS; also support explicit USD records |
| Time zone | `America/Argentina/Cordoba` as a useful initial default **only if appropriate**, otherwise device current time zone; keep date-only semantics independent from UTC timestamps |
| Payment reminders | 3d, 1d, due day; 09:00 local, configurable |
| Payments | Bills don't count in **paid spending** until marked paid; unpaid obligations displayed separately |
| Unknown invoice fields | Blank + "Revisar"; never fabricate a date or amount |
| Duplicate detection | Warn and offer open existing; do not silently import twice |
| Business model | Free MVP, monetization is a later experiment (earlier idea: optional $4–8/month Pro tier, not a verified price) |

## 3. Personas and user stories

**Primary user:** one person manually tracking household monthly expenses in Argentina, including utilities and bills that can be unpaid.

- **US-01:** As a user, I can enter an expense manually in ARS or USD so tracking works without documents.
- **US-02:** As a user, I can photograph a receipt and review merchant/date/amount/category before saving a paid expense.
- **US-03:** As a user, I can import a gas invoice from PDF or camera and see the extracted amount and first payment deadline.
- **US-04:** As a user, I can edit any OCR suggestion and see the original document so I can correct mistakes.
- **US-05:** As a user, I can receive a local reminder **before a confirmed bill due date**, even if the app is not open at delivery time, subject to iOS permissions/system behavior.
- **US-06:** As a user, I can mark a bill paid and have its reminder requests canceled and its payment reflected once in my expenses.
- **US-07:** As a user, I can tell what's paid, unpaid, and overdue without confusing due dates and transaction dates.
- **US-08:** As a user, I can view spending by category/month and inspect amounts in separate currencies.
- **US-09:** As a user, I can search/filter past transactions and edit/delete them safely.
- **US-10:** As a user, I can use all required features offline and avoid uploading my financial documents to third parties.

## 4. UX/navigation contract

**Tab 1: Inicio**

- Header with current calendar month + previous/next month controls.
- KPI cards: **Gastado (pagado)**, **Pendiente de pago**, **Facturas vencidas** (count/amount), all for selected currency.
- Category spending chart and category totals based on actual paid expenses; percentages must sum to ~100% subject to rounding.
- Upcoming bills: ordered by earliest confirmed first due date; status chips `Pendiente`, `Vence hoy`, `Vencida`, `Pagada`.
- Main CTA **Escanear** opens action sheet `Factura`, `Ticket`, `Gasto manual`.

**Tab 2: Facturas**

- Segments: `Pendientes`, `Pagadas`, `Todas`.
- Invoice cards show provider, amount + currency, first due date, optional second due date, status and reminder indicator.
- `+` options: camera, import PDF/image, manual bill.
- Detail view: editable fields, original attachment preview, payment status, mark paid action, notification preferences, delete action.
- If both "primer vencimiento" and "segundo vencimiento" exist: display both explicitly; **default reminders use the first confirmed due date**; do not assume second amount equals first. Once first date has passed, show relevant second due date/amount if known; avoid representing the first date as still payable without penalty.

**Tab 3: Gastos**

- Chronological list; each row with merchant/description, category, date, amount, currency.
- Filters by month, category, currency; search text and paid expenses only (unpaid belong in Bills).
- Add/edit/delete manual expense; open linked bill when present. Receipt images may be attached.

**Tab 4: Ajustes**

- Currency default, reminder enabled/disabled, offsets and local reminder time, notification authorization state, privacy explanation, language preference (initially Spanish), delete all local data with confirmation.
- Provide link to iOS Settings when permissions denied; do not nag repeatedly.

**Receipt/bill import screen**

- Step states: `Seleccionar documento` → `Procesando` → `Revisar datos` → `Guardar`.
- Show progress and cancellation. Show a preview of imported pages; for multi-page PDFs, indicate total pages and extraction status.
- Extracted fields with provenance/confidence labels (`Sugerido`, `Confirmado`, `Revisar`). Low-confidence or conflicting candidates require user selection.
- Keep a clear distinction between **document date**, **purchase date**, **first due date**, **second due date**, **payment date**.
- All text inputs, amount inputs, date pickers, errors, and primary buttons work with Dynamic Type and VoiceOver.

**UX microcopy (Spanish)**

- `Importar factura`, `Escanear ticket`, `Fecha de vencimiento`, `Primer vencimiento`, `Segundo vencimiento`, `Importe a pagar`, `Marcar como pagada`, `Recordatorios`, `Revisá los datos antes de guardar`, `No pudimos identificar el vencimiento`, `Activar notificaciones`, `Todavía no hay facturas`.

## 5. Data architecture and invariants

**Use value types in the portable core; map to SwiftData @Model classes in the iOS persistence adapter.** Use stable `UUID` IDs; timestamps and date-only fields must be modeled deliberately. Monetary values should **never** use binary floating point for accounting arithmetic.

### 5.1 Money

`Money { amountMinor: Int64, currencyCode: String }`

- ARS 29,169.65 → `amountMinor = 2_916_965`, `currencyCode = "ARS"`.
- ARS 1,590.00 → `159_000`; USD 5.00 → `500`.
- Store decimal currencies as **minor integer units** (for ARS/USD, 100 minor units per unit); centralize per-currency scale and parsing. No `Double` for stored amounts, and no currency conversion in MVP.
- Use localized `NumberFormatter` / `Decimal` for entry and formatting, with explicit currency. Parsing examples: `$29.169,65` (ARS), `29 169,65`, `ARS 29.169,65`, `U$S 5,00`, `USD 5.00`, `$736.941,85`. When separators conflict or currency ambiguous, require review.

### 5.2 Core entities

**Category**

- `id: UUID`; `name: String`; `iconName: String`; `colorToken: String`; `isSystem: Bool`; `sortOrder: Int`.
- Seed categories: `Suministros`, `Vivienda`, `Tarjeta`, `Salud`, `Monotributo`, `Administrativo`, `Supermercado`, `Restaurantes`, `Transporte`, `Entretenimiento`, `Compras`, `Otros`.
- Preserve user-editable names. Category override always wins over automatic suggestion.

**Merchant** (or `Payee`)

- `id: UUID`; `displayName: String`; `normalizedName: String`; `aliases: [String]` via persistable representation; `defaultCategoryID: UUID?`; `updatedAt: Date`.
- Normalize diacritics, punctuation and whitespace for matching; avoid accidental merging of unrelated vendors.

**Bill** — unpaid obligation or previously paid invoice

- `id: UUID`
- `providerName: String` (required after review)
- `categoryID: UUID`
- `firstAmountMinor: Int64` (required), `currencyCode: String` (required)
- `firstDueDate: LocalDate` (required for reminders; allow saving a bill with unknown due date but **no** reminder and a prominent warning)
- `secondDueDate: LocalDate?`, `secondAmountMinor: Int64?`
- `issueDate: LocalDate?`, `billingPeriodText: String?`, `invoiceNumber: String?`
- `reference: String?` (sensitive; do not include in notification bodies)
- `status: unpaid | paid` (do not persist `overdue` as the bill's status)
- `paymentDate: LocalDate?`, `linkedExpenseID: UUID?`
- `attachmentID: UUID?`, `source: manual | camera | photos | file`
- `remindersEnabled: Bool`, `confirmedFields: Set<...>` or equivalent review metadata
- `createdAt`, `updatedAt`; `notes: String?`

**Expense** — financial spending record

- `id: UUID`; `payeeName: String`; `details: String?`; `amountMinor: Int64`; `currencyCode: String`; `transactionDate: LocalDate`; `categoryID: UUID`
- `source: manual | scannedReceipt | paidBill`; `linkedBillID: UUID?`; `attachmentID: UUID?`
- `includeInSpending: Bool = true` (to avoid double counting e.g. card statement settlement when individual card purchases are already entered)
- `createdAt`, `updatedAt`.

**Attachment**

- `id: UUID`, private sandbox-relative path, original file name/media type, `sha256`, import source, size in bytes, `createdAt`.
- Private storage; no absolute external bookmarks required for copied documents. Delete files when no longer referenced; never log extracted financial text.

**ReminderSettings** (singleton or model)

- `notificationsEnabled: Bool`, `offsetDays: [Int] = [3,1,0]`, `localHour: Int = 9`, `localMinute: Int = 0`, timezone behavior (device local), optional per-bill override.

**ImportDraft** (ephemeral; never a finalized bill before review)

- `sourceDocumentID`, `documentKind: bill | receipt | unknown`, structured proposed fields, confidence/provenance per field, `warnings: [String]`, `ocrText` transient, `isUserConfirmed`.

**LocalDate**

- Represent a civil date (`year`, `month`, `day`) as a portable value type. Convert to calendar date/time using a specified calendar and time zone at the iOS boundary.
- Don't store invoice due dates as UTC midnight and then display them in another zone. Example: `24/11/2026` means **November 24** in the user's local calendar irrespective of DST/UTC shifts.

### 5.3 Invariants and transitions

1. A bill starts `unpaid`. Saving it does **not** create a paid expense or increase `Gastado`.
2. `markPaid(billID, paymentDate, actualAmount?)`: atomically sets bill paid, records payment date and **creates exactly one linked expense**, using the confirmed amount (or explicitly entered actual amount).
3. Calling `markPaid` repeatedly must be idempotent; do not create another expense.
4. `markUnpaid(billID)`: transition explicitly requested by user, cancel/update linked paid expense **with confirmation**, clear payment date, reschedule future reminders if eligible. Prefer update/delete transactionally. Never leave an orphan expense or broken ID reference.
5. If a paid bill's amount/category/provider/payment date changes, update its linked expense consistently. If deleting a paid bill, ask whether to delete the linked expense and attachment; keep referential integrity.
6. An imported receipt saved as an expense creates an `Expense`, not an unpaid `Bill`.
7. Dashboard **paid spending** = sum of included paid expenses within selected calendar month and selected currency. **Pending obligations** = sum of unpaid bills with applicable due dates/amounts; present unpaid total separately from spending.
8. If a credit-card statement is entered as a settlement and its individual purchases already exist, allow `includeInSpending = false`; default can remain true when only the statement is tracked. Explain this toggle.
9. Never sum across currencies without an explicitly chosen exchange rate. No FX rate fetch in MVP.
10. Identical bill import should not create duplicate records by default: compare document hash first, then normalized provider + invoice number + issue/period (if available); if uncertain, show a duplicate warning, not an auto-merge.
11. Invalid/ambiguous date, negative amount, future payment date and second due date before first due date must be handled deliberately; provide validation messages. Refunds are out of scope unless explicitly supported with signed-amount semantics.
12. Changes are persisted before notification synchronization; failed notification scheduling must not roll back an otherwise valid bill.

## 6. Import, OCR, and extraction design

### 6.1 Import sources

- **Camera:** `VisionKit` document scanner when supported, otherwise a camera capture via AVFoundation/UIImagePicker-compatible flow; apply correct permission strings and handle denial. Mult-page scanning desirable.
- **Photos:** `PhotosPicker` using only user-selected images; avoid requesting entire photo-library permission unnecessarily.
- **Files:** SwiftUI `.fileImporter`, security-scoped access as needed; copy into private sandbox immediately; support local PDF/image MIME/UTTypes.
- **PDF:** Use `PDFKit` to read embedded text where possible, then rasterize pages and apply OCR when needed. Enforce a sane page/size cap for MVP (e.g. max 10 pages and 20 MB, user-visible error), process asynchronously off main thread.
- Preserve orientation and reasonable OCR resolution, while downsampling enormous photos to avoid memory pressure. All processing stays on device.

### 6.2 Pipeline

```
User-selected image/PDF
  -> validate file, copy into private temporary storage
  -> extract per-page text (PDF text layer and/or Vision VNRecognizeTextRequest)
  -> normalize lines while preserving raw evidence/line positions
  -> document-kind detection (bill vs receipt; let user override)
  -> deterministic candidate extraction + rankings
  -> optional AI enhancement ONLY on supported devices, after fallback exists
  -> field validation + ambiguity flags
  -> editable review screen with document preview
  -> user confirms -> commit SwiftData data + attachment
  -> if unpaid bill has confirmed due date: synchronize local notifications
```

Use an `InvoiceParser` protocol and implementations that can be unit-tested with plain text. Keep `OCRService`, `InvoiceParser`, and `DraftReview` independent; don't tie parsing to SwiftUI views.

### 6.3 Fields and detection heuristics

- **Provider / merchant:** prominent header names, known aliases, proximity to invoice labels. Do not confuse payment processor, bank, or barcode text with merchant.
- **Document type:** invoice signals `Factura`, `Liquidación`, `Vencimiento`, `Período`, `N° cliente`; receipt signals `Ticket`, `Total`, item lines, purchase time. User controls result if ambiguous.
- **Amount:** rank phrases `Importe a pagar`, `Total a pagar`, `Total factura`, `1er vencimiento`, `2do vencimiento`, `Saldo`, `TOTAL`; distinguish subtotals, taxes, overdue balance, barcodes, and invoice/reference numbers. Show candidate options when uncertain.
- **Due dates:** support Spanish patterns `Vencimiento`, `Fecha de vencimiento`, `1º vencimiento`, `Primer vencimiento`, `2º vencimiento`, `Segundo vencimiento`, `Pagar hasta`, plus date forms `dd/MM/yyyy`, `dd-MM-yyyy`, and textual month names if justified.
- **Date priorities:** explicit `primer vencimiento` > general `vencimiento`; an issue date `Fecha de emisión` is not a due date. A spreadsheet row date is not a due date.
- **Provider-specific layouts:** offer pluggable providers/regex configurations later. Generic parser must still work with unfamiliar utility companies.
- **Confidence:** evidence-based score from label proximity, OCR character confidence, syntactic validity, repeated agreement. **Thresholds are heuristics**, not calibrated probabilities; label the UI accordingly.
- **Never use an LLM to invent a missing due date**. If OCR cannot find a unique valid deadline, leave it blank and require the user to choose one before scheduling a reminder.
- For a past first due date and known second due date, show both and any distinct amount. Don't automatically use second date/amount without clear extraction and confirmation.
- Extract invoice/account/reference numbers when available, store locally but never in reminder notification body.

### 6.4 Locale examples / synthetic fixtures

These are **fake** documents for testing, not the user's actual invoices:

```text
ECOGAS (SYNTHETIC EXAMPLE)
Factura Nº 0001-00001234
Fecha de emisión: 12/11/2026
Período facturado: Octubre 2026
Primer vencimiento: 24/11/2026
Importe 1er vencimiento: $29.169,65
Segundo vencimiento: 03/12/2026
Importe 2do vencimiento: $30.250,00
```

Expected extraction: provider `Ecogas`, first due `2026-11-24`, first amount minor `2916965` ARS, second due `2026-12-03`, second amount minor `3025000` ARS, issue date `2026-11-12`, invoice `0001-00001234`. **Every field still requires visual user review.**

```text
SUPERMERCADO DE PRUEBA
FECHA 18/11/2026
TOTAL $48.750,00
GRACIAS POR SU COMPRA
```

Expected: receipt, purchase date `2026-11-18`, amount minor `4875000` ARS, suggested category `Supermercado`, no due date.

Further fixtures: `Fecha de emisión` but no `Vencimiento`; two different due dates and amounts; bad photo `24/1I/2026`; price plus taxes and subtotal; different punctuation; bilingual invoice; no amount; no date; two currencies; negative/credit note; invalid PDF; duplicate import; 10-page document.

### 6.5 Automatic categorization

A deterministic baseline is a key MVP promise:

1. Exact normalized merchant mapping from saved user preferences.
2. Provider alias/keyword mapping (Ecogas → Suministros; OSDE → Salud; rent/alquiler → Vivienda; grocery/supermarket → Supermercado; etc.). These are examples and must be overridable.
3. Description keyword classifier, then `Otros` fallback.
4. User correction updates default category for the merchant **only with an explicit toggle/consent**, never overwrites historical categories silently.

Optional `FoundationModelsClassifier` may later enhance this on Apple Intelligence-enabled devices; it is **not a dependency** for P0. Foundation Models availability depends on OS, supported iPhone, enabled Apple Intelligence, model readiness, language, and region. Always feature-detect and fail over to rules.

## 7. Notification engine contract

Use **`UNUserNotificationCenter` local notifications**, never remote push for MVP.

### Reminder scheduling

- Ask for notification authorization **in context** when user first enables reminders, not at cold launch.
- A confirmed bill with `status = unpaid`, `remindersEnabled = true`, a valid first due date, and authorized notification access is eligible.
- Default offsets `[3,1,0]`, scheduled at **09:00 device-local wall-clock time**. User can change time and offsets.
- Build stable identifiers, e.g. `bill.<UUID>.d-3`, `.d-1`, `.d0`; synchronize by canceling old requests and adding current ones. If the due date or settings change, reschedule deterministically.
- Skip any reminder whose fire time is already past. If all are past, show `Vencida` in-app rather than attempting a past notification.
- On `markPaid`, delete, or disable reminders, **remove pending requests** associated with the bill. Delivered notifications may remain in Notification Center: remove those associated with the bill when sensible.
- Reconcile pending reminders at app startup / foreground, after import, after edits and after relevant settings changes. Handle time-zone changes.
- iOS may cap how many local notifications remain scheduled: prioritize the nearest due reminders and maintain a **bounded rolling queue** (target well under 64 pending requests); resynchronize when app opens. Never promise unlimited future notifications while app has been unopened for months, because there is no backend/background guarantee.
- Notification delivery is system-controlled and **not guaranteed at an exact second**, especially with Focus and user configuration.

### Notification text and privacy

Default on lock screen: `Tenés una factura próxima a vencer` / `Revisá tus pagos en SmallBill AI` (no account number or precise amount). Optionally user-selectable richer details later.

Example days: gas first due **24 Nov 2026** → schedule **21, 23 and 24 November** at 09:00, provided those days are in the future at scheduling time. This is synthetic, **not** a verified real due date.

Notification tap opens the corresponding bill detail using a stable bill UUID, with graceful fallback if deleted.

### Permission and error handling

- Denied/not determined: bill still saves; show clear in-app alert that reminders are off + a Settings link.
- Scheduling failure: show nonblocking status, save bill, retry on next app activation.
- If device clock/timezone changes, make best-effort reconciliation when app activates.
- No silent network requirement, no automatic monthly repeating unknown deadline.

## 8. Calculation and reporting semantics

For the selected **calendar month** and selected **currency**:

- `PaidSpending = SUM(Expense.amountMinor WHERE includeInSpending && transactionDate in month && currency matches)`.
- `PendingBills = SUM(Bill.firstAmountMinor WHERE unpaid && firstDueDate in month && currency matches)`; show a distinct `UndatedPendingBills` count/total when due date unknown. A bill overdue from last month appears in the **overdue list** regardless of current month's calendar filter; don't hide unpaid debt accidentally.
- `OverdueBills = Bills WHERE unpaid && firstDueDate < today` (with secondary-deadline context shown separately; avoid incorrectly claiming full disconnection at second date).
- `PaidBillObligations` and `UnpaidBillObligations` may be displayed as separate bill-only metrics; **never add unpaid bills to actual paid spending**.
- Category shares = category spending / total included paid spending for **same month and currency**; show empty state on 0.
- Comparison to prior month: P1; if included in MVP implementation, use deterministic arithmetic and guard zero denominator.
- Monthly boundary: use local calendar + date-only values; no UTC-edge errors at midnight.

## 9. Swift architecture and repository layout

Suggested structure (adapt to verified `xtool new` template, ensuring xtool compatibility):

```text
SmallBillAI/
├── Package.swift                    # SwiftPM; Swift 6.4 tools version if supported
├── Package.resolved
├── xtool.yml                        # xtool app bundle settings and bundle ID
├── README.md                        # Linux setup, commands, screenshots, limitations
├── DECISIONS.md                     # substantial technical departures
├── .gitignore
├── Sources/
│   ├── SmallBillCore/              # Foundation-only, Linux unit-testable
│   │   ├── Models/                  # Money, LocalDate, Bill/Expense value models
│   │   ├── Parsing/                 # MoneyParser, DueDateParser, InvoiceParser
│   │   ├── Categorization/          # Rules and normalized merchant aliases
│   │   ├── Analytics/               # Dashboard calculations
│   │   └── Reminders/               # Pure reminder schedule planner
│   └── SmallBillApp/               # iOS-only target compiled with iOS SDK
│       ├── SmallBillApp.swift       # @main
│       ├── UI/                      # SwiftUI tabs, views, view models, components
│       ├── Data/                    # SwiftData @Model objects and repository adapters
│       ├── Capture/                 # Camera/Photos/file importer
│       ├── OCR/                     # Vision and PDFKit adapters
│       ├── Notifications/           # UserNotifications adapter
│       ├── Storage/                 # Private attachment file store
│       └── Resources/               # Strings, icons/assets, local mock data
├── Tests/
│   └── SmallBillCoreTests/          # Linux `swift test` coverage
│       └── Fixtures/               # synthetic OCR/text fixtures
├── scripts/
│   ├── test-linux.sh
│   ├── build-ios.sh                 # actual xtool invocation after validation
│   └── verify-ipa.sh               # validate structure/artifact, if produced
└── dist/                            # ignored IPA build outputs
```

**Architecture:** MVVM at the view layer + repository/service protocols. Use dependency injection for OCR, parser, persistence, and notifications so that UI previews and tests use fakes.

Protocols/concepts:

```swift
protocol DocumentTextExtractor {
    func extractText(from input: DocumentInput) async throws -> ExtractedDocument
}
protocol InvoiceParsing {
    func parse(_ text: ExtractedDocument) -> ImportDraft
}
protocol ExpenseRepository { /* CRUD, query by month/category/currency */ }
protocol BillRepository { /* CRUD, query by due date/status */ }
protocol ReminderScheduling { /* sync, cancel, authorization state */ }
protocol Categorizing { /* suggest category, allow overrides */ }
```

The protocols are illustrative signatures; adjust if portability/Swift concurrency requires. Ensure Swift 6.4 strict concurrency compatibility; `@MainActor` for UI state, `Sendable` data transfer, cancellable document work, no long OCR/IO work on the main actor.

SwiftData `@Model` persistence is an **iOS adapter**; domain model serialization and parsing are Foundation-only. Model schema changes should be versioned/migration-ready (avoid premature heavyweight migration frameworks).

### iOS framework mapping

| Function | Framework/tech | Notes |
|---|---|---|
| UI/navigation | SwiftUI | iPhone-native, dynamic type, light/dark mode |
| Database | SwiftData | iOS 17+, local-only; no CloudKit sync |
| Images/camera | VisionKit / AVFoundation / PhotosUI | Permission handling, selected photos preferred |
| PDF | PDFKit | Extract embedded text; render pages for OCR fallback |
| OCR | Vision (`VNRecognizeTextRequest`) | `.accurate` mode; consider Spanish recognition language support and test on device |
| On-device AI | Rules for P0; Foundation Models optional P1 | Device/OS/language availability gate |
| Graphs | Swift Charts | Use paid-expense data only |
| Reminders | UserNotifications | Stable IDs, reschedule and cancel |
| File handling | FileManager + app sandbox + file protection | Copy imports into app container |
| Secure prefs | AppStorage/UserDefaults for nonsecret prefs | Don't put account references/financial data in UserDefaults |

## 10. Linux build, unsigned IPA, and iPhone handoff

**User-prescribed workflow takes precedence:** Swift 6.4 + SwiftPM + `swift test` on Linux, xtool with an **installed iOS SDK**, **unsigned iPhone IPA**, iLoader installation/testing, Xcode for macOS-only checks/signing/App Store work.

### Prerequisites (do not assume already installed)

- Linux Swift 6.4 installed and visible as `swift --version`.
- `xtool` installed, `xtool --help` works; its SDK setup complete, e.g. `swift sdk list` shows the Darwin SDK installed through xtool.
- Apple iOS SDK obtained/configured through the official xtool installation process. Follow applicable Apple SDK licensing.
- Correct arm64 iPhone device target, supported iOS deployment version, bundle identifier, app icon/entitlement configuration.
- iLoader installed on Linux (official source only); device trusted/paired, Developer Mode if needed; Apple's signing/provisioning requirements remain in force.

### Required commands/checkpoints

```bash
swift --version
swift package --version
swift test                    # portable core package, Linux host
xtool --help
swift sdk list
# See current xtool documentation and `xtool dev --help` for actual iOS build workflow.
# xtool's documented bootstrap workflow includes `xtool new` and `xtool dev`.
```

**Important:** `xtool dev` may sign and install rather than produce a standalone unsigned IPA. The agent must inspect the installed version for a **supported build/package/export** path and produce the requested **unsigned** IPA when possible. If unsupported, do not invent an export subcommand: provide the closest verified reproducible app build artifact plus a clear explanation and instructions for packaging/signing in the owner's iLoader workflow. An `.ipa` is generally a ZIP archive containing `Payload/<AppName>.app`; simply renaming arbitrary build output is not sufficient. Validate executable architecture, bundle metadata, embedded resources, entitlements, and expected archive structure. The IPA file's *existence* does not prove it can be installed.

**iLoader signing note:** iLoader's documented sideloading flow provisions/signs apps using Apple developer credentials/certificates. The owner asked for an **unsigned IPA as the transfer artifact**, then iLoader installation. Keep these steps distinct. Never add fake entitlements, embed secrets, or claim an unsigned app is directly installable on stock iOS.

**Mac stage (optional for this agent's Linux phase):** Xcode scheme checks, Simulator flows, Instruments, device signing, TestFlight and App Store distribution. Report as **not run** if unavailable.

**Required handoff files:**

- `README.md` with full setup and actual commands run/outputs observed.
- `scripts/test-linux.sh`, `scripts/build-ios.sh` and `dist/SmallBillAI-unsigned.ipa` **if successfully produced**.
- A brief `BUILD_REPORT.md` covering: Linux test pass/fail, iOS cross-build pass/fail, IPA artifact/signing status, expected iPhone manual test steps, known platform limitations.

## 11. Privacy, security, and reliability

- **Offline-first and local-only**: all images, OCR text, bill data and expenses remain on device. No analytics, telemetry, cloud OCR, external AI calls, or remote logging.
- Request camera/notifications only when needed; PhotosPicker with user-selected scope. Clearly disclose what is stored and why.
- File protection for stored attachments and app database as appropriate for normal device access; avoid printing invoices/amounts/identifiers to `os_log` or crash output.
- Error logs should include stable technical error codes, not OCR text or receipt images.
- Keep private attachments in app support/documents directory (not temporary only); exclude disposable OCR caches from backups; evaluate whether persistent user documents should participate in device backups and state this plainly in Settings.
- Deleting a bill/expense appropriately removes orphan attachments; **Delete all data** wipes local records + attachments + pending reminders with a confirmation prompt. App uninstall ordinarily removes sandbox data.
- All data model operations should be consistent under interruption. The UI must not show "saved" until persistence succeeds.
- Robust empty/loading/error/cancellation states. Memory-conscious OCR and pagination; do not process large PDFs synchronously on the main thread.
- Permissions denied, missing camera hardware, malformed documents and no OCR recognized must have a manual-entry fallback.
- Sensitive invoice fields (account identifiers, payment references) must not be exposed on lock-screen notifications by default.

## 12. Test strategy (must implement)

### Portable unit tests (`swift test` on Linux)

- `MoneyParser`: `$29.169,65`, `$736.941,85`, `ARS 1.590,00`, `USD 5.00`, bad separators, zero, invalid, overflow.
- `LocalDate` and date extraction: `24/11/2026`, `03-12-2026`, distinguish date of issue vs due, reject impossible `31/02/2026`, OCR typo candidates, timezone boundary.
- Invoice parser: synthetic gas invoice with 2 due dates + 2 amounts, single due, missing due, missing amount, receipt no due, contradictory totals.
- Categorization: Ecogas, OSDE, grocery names, unknown `Otros`, merchant correction persistence logic.
- Analytics: paid vs unpaid separation, ARS/USD isolation, month boundaries, `includeInSpending = false`, totals from empty sets and zero denominator.
- Reminders pure planner: offsets `[3,1,0]`, same-day schedules, skip past times, crossing month/year, date changes and idempotent identifiers.
- State invariants: mark paid twice → exactly 1 expense; mark unpaid updates both records; edits update linked expense; delete paths; duplicate detector.

### iOS integration/manual on real iPhone

- Import image via camera and Photos, PDF via Files; inspect preview, processing state and original page.
- Test with at least 5 **synthetic or consented** Argentine-style gas/utility documents and several shopping receipts. Do not commit real invoices.
- iOS permissions: never asked, authorized, denied, revoked later. Validate notification delivery in conditions supported by iOS (app foreground/background/closed), and distinguish scheduling from actual delivery.
- Due today, due tomorrow, already overdue, first/second deadlines with penalty amount, bill with no date.
- Mark paid cancels pending reminders, relaunch retains state, reopening paid bill shows linked expense, no duplicate.
- Offline/airplane mode: manual entry, OCR, saving and reminders work without network.
- Locale/currency (Spanish Argentina, ARS/USD), accessibility (VoiceOver, Dynamic Type), light/dark mode, small iPhone layout.
- Device storage errors and corrupt PDF handling; confirm no sensitive data printed in logs.

### Objective quality gates

- **P0 logic tests pass** with `swift test` on Linux.
- **iOS code compiles/cross-builds** with verified installed SDK and xtool; or report precise environmental blocker.
- Importing valid supported documents never skips review or creates unpaid reminders without confirmed dates.
- A single paid bill produces **one** counted expense, even after repeated taps/launches.
- No accidental cross-currency totals.
- Saving bills works even if notifications are denied; the app clearly indicates reminders are disabled.
- Local-only processing and no hidden network dependency in the MVP.

## 13. Implementation milestones / coding-agent task queue

Work in this order and ship a compilable increment after each stage:

**M0. Bootstrap/toolchain:** Verify Swift/xtool/iOS SDK, use xtool SwiftPM template, create app shell and portable core, configure Bundle ID and `.gitignore`, make Linux test command run.

**M1. Domain/persistence:** Implement Money, LocalDate, Category, Merchant, Bill, Expense, Attachment, repositories, seed categories and linked bill payment invariants. Add Linux tests and local CRUD UI.

**M2. Navigation/manual entry:** Build Home, Bills, Expenses, Settings tabs; manual add/edit/delete; paid/unpaid transitions, empty states, basic search filters.

**M3. Import/OCR:** Files/Photos/camera import, private attachment storage, PDFKit extraction and Vision OCR, import draft/review UI; manual fallback and synthetic fixtures.

**M4. Parsers/categorization:** Argentine amount/date extraction, first/second due date detection, confidence flags, category rules, duplicate warnings; prioritize a gas invoice end-to-end.

**M5. Notifications:** Permission state, deterministic reminder planning, scheduling/cancellation, reconciliation on changes/foreground, Settings preferences and in-app due/overdue status.

**M6. Dashboard/polish:** Monthly paid spending, pending and overdue obligations, charts, locale formatting, accessibility, privacy and deletion; complete error cases.

**M7. Packaging/handoff:** Run all Linux tests, iOS cross-build, create/validate unsigned IPA if toolchain supports, update README/build report, provide exact iLoader manual test steps and clearly list unverified device tests.

## 14. Definition of done / acceptance scenarios

**A. Gas invoice reminders**

Given a synthetic gas invoice with `Primer vencimiento: 24/11/2026` and `Importe: $29.169,65`, when imported, user reviews and confirms `Ecogas / Suministros / ARS 29,169.65 / 24 Nov`, then app saves an **unpaid bill** and schedules eligible 3-day, 1-day and due-day reminders when notification authorization is granted. If the current date is after an offset, only future reminders are scheduled. The invoice's issue date is not used as the deadline.

**B. Payment completion**

Given an unpaid bill, when user marks paid once (or taps the action repeatedly), the bill becomes paid, a single expense with the chosen payment date is linked, the Home paid total increases once, and the bill's pending reminder requests are removed. Relaunch retains state.

**C. Unknown due date**

Given an invoice containing only `Fecha de emisión`, OCR must not hallucinate a due date. The review screen shows no confirmed due date and no reminders are scheduled; the user can enter the due date manually.

**D. Receipt expense**

Given a photographed grocery receipt totaling ARS 48,750.00, the user sees amount/date/provider/category suggestions, can correct them, and saves an expense included in paid-spending category totals without creating an unpaid bill.

**E. Offline and permissions**

With airplane mode and notifications denied, manual expenses, imports, OCR and storage still work. Bills explain that reminders are off and provide a path to Settings. The app never silently uploads any file.

**F. Dual currencies**

A paid ARS expense and paid USD expense remain in separate charts/totals. Neither is auto-converted. The UI allows switching the displayed currency.

**G. Duplicate protection**

Re-importing the exact same invoice prompts the user that it might already exist and offers to open the existing bill. No duplicate expense or bill is silently created.

**H. Build handoff**

Agent reports `swift test` result, xtool iOS build result, whether `.ipa` exists and whether it is **unsigned** or signed, build prerequisites, and manual install/test steps for iLoader. Agent does not mark an iPhone installation as successful unless the owner confirms it.

## 15. Known constraints and pitfalls

- A **utility invoice** is not equivalent to a shopping receipt: due dates, second due dates, account identifiers and unpaid state require a separate workflow.
- On-device OCR is practical without generative AI; the iOS 17+ baseline must **not** rely on Apple Intelligence hardware or Foundation Models.
- Apple Foundation Models are optional P1 on eligible iOS versions/devices with availability checks; do not assume they work on every iPhone or language/region.
- `swift test` on a **Linux host** validates portable code; it is **not** an iOS Simulator run, and does not automatically compile all Apple frameworks.
- An **unsigned IPA** is an output artifact, not proof of installability. iLoader's installation process may require proper Apple signing/provisioning and the owner's device-specific setup.
- Local iOS notifications work after being scheduled but are affected by user permissions, Focus, system behavior, notification-queue capacity, and app-open reconciliation. There is no backend to discover/schedule a brand-new future bill.
- Data privacy and accurate financial math take precedence over an "AI" marketing feature. Keep deterministic calculations and human verification for payments/due dates.
- The spreadsheet screenshot contains category/payment patterns and totals, **not** real evidence of specific invoice deadlines. Do not use it to seed actual invoice due dates.

## 16. Documentation and authoritative references (for the coding agent)

These URLs were checked while preparing this specification on 2026-11-18. Re-check current SDK/API/tool behavior during implementation.

- Swift 6.4 release: https://www.swift.org/blog/swift-6.4-released/
- Swift Linux installation: https://www.swift.org/install/
- xtool repository: https://github.com/xtool-org/xtool
- xtool Linux SDK setup: https://github.com/xtool-org/xtool/blob/main/Documentation/xtool.docc/Installation-Linux.md
- xtool first-app tutorial: https://github.com/xtool-org/xtool/blob/main/Documentation/xtool.docc/First-app.tutorial
- Official iLoader: https://iloader.app/
- Apple Vision text recognition: https://developer.apple.com/documentation/vision/recognizing-text-in-images
- Apple PDFKit: https://developer.apple.com/documentation/pdfkit
- Apple SwiftData: https://developer.apple.com/documentation/swiftdata
- Apple local notifications: https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app
- Apple Foundation Models: https://developer.apple.com/documentation/foundationmodels
- Apple Intelligence availability: https://support.apple.com/en-us/121115

## 17. Final coding-agent directive

**Start implementing this repository now.** Create real SwiftPM targets, SwiftUI views, domain types, persistence, parsers, the gas-invoice review flow, local notifications, and tests according to the priorities above. Prefer a small functional vertical slice (manual bill → scheduled reminder → mark paid → spending dashboard), then add camera/PDF OCR. Make the core testable with Swift 6.4 on Linux, build the iOS target using xtool and an installed SDK, and package an unsigned iPhone IPA where supported. Do not substitute web/Android/desktop, invent payments/deadlines, silently add cloud services, or claim an unperformed device test passed.
