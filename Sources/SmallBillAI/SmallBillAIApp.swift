#if os(iOS)
import SmallBillImport
import SmallBillCore
import SwiftUI
import UserNotifications

@main
struct SmallBillAIApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var delegate
    @State private var store: AppStore?
    @State private var rates = ARQQuoteStore()
    @State private var storageProblem: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    RootView(delegate: delegate)
                        .environment(store)
                        .environment(rates)
                } else {
                    ContentUnavailableView {
                        Label(tr("No se pudo abrir SmallBill AI"), systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(storageProblem ?? tr("Revisá el espacio disponible en el iPhone y volvé a intentar."))
                    } actions: {
                        Button(tr("Reintentar"), action: openStore)
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "es_AR"))
            .task { if store == nil { openStore() } }
        }
    }

    private func openStore() {
        do {
            store = try AppStore(repository: SharedLedgerRepository.openForApp())
            storageProblem = nil
        } catch SharedImportError.unavailable {
            storageProblem = message(for: SharedImportError.unavailable)
        } catch StorageError.busy {
            storageProblem = message(for: StorageError.busy)
        } catch {
            storageProblem = tr("No pudimos abrir el registro. Revisá el espacio disponible y volvé a intentar.")
        }
    }
}

@MainActor
final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var billID: UUID?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo["billID"] as? String,
              let id = UUID(uuidString: raw) else { return }
        await MainActor.run { billID = id }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

enum RecordRoute: Hashable {
    case bill(UUID)
    case expense(UUID)
}

enum SheetRoute: Identifiable {
    case importAnyDocument
    case importDocument(DocumentKind)
    case sharedInbox
    case expenseFilters
    case manualExpense

    var id: String {
        switch self {
        case .importAnyDocument: "import"
        case .importDocument(let kind): kind.rawValue
        case .sharedInbox: "shared-inbox"
        case .expenseFilters: "expense-filters"
        case .manualExpense: "manual-expense"
        }
    }
}

struct RootView: View {
    private enum Tab: Hashable { case home, bills, expenses }

    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @ObservedObject var delegate: NotificationDelegate
    @State private var tab = Tab.home
    @State private var billsPath = [RecordRoute]()
    @State private var sheet: SheetRoute?
    @State private var expenseFilters = ExpenseFilters()
    @State private var missingBill = false
    @State private var refreshProblem: String?
    @State private var sharedEntries = [SharedImportInbox.Entry]()
    @State private var seenShares = Set<UUID>()
    @State private var firstSharedEntry: SharedImportInbox.Entry?

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeView(sharedCount: sharedEntries.count) { route in
                    if case .sharedInbox = route { firstSharedEntry = nil }
                    sheet = route
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink {
                            SettingsView {
                                expenseFilters = ExpenseFilters()
                                refreshSharedImports(presentNew: false)
                            }
                        } label: {
                            Label(tr("Ajustes"), systemImage: "gearshape")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if #available(iOS 26, *) {
                            importButton.buttonStyle(.glassProminent)
                        } else {
                            importButton
                        }
                    }
                }
                .recordDestinations()
            }
            .tabItem { Label(tr("Inicio"), systemImage: "house") }
            .tag(Tab.home)

            NavigationStack(path: $billsPath) {
                BillsView { sheet = $0 }
                    .recordDestinations()
            }
            .tabItem { Label(tr("Facturas"), systemImage: "doc.text") }
            .tag(Tab.bills)

            NavigationStack {
                ExpensesView(open: { sheet = $0 }, filters: $expenseFilters)
                    .recordDestinations()
            }
            .tabItem { Label(tr("Gastos"), systemImage: "creditcard") }
            .tag(Tab.expenses)
        }
        .sheet(item: $sheet, onDismiss: { refreshSharedImports() }) { route in
            NavigationStack {
                switch route {
                case .importAnyDocument:
                    ImportView(kind: .bill, detectsKind: true)
                        .recordDestinations()
                case .importDocument(let kind):
                    ImportView(kind: kind)
                        .recordDestinations()
                case .sharedInbox:
                    SharedInboxView(entries: $sharedEntries, initialEntry: firstSharedEntry)
                        .recordDestinations()
                case .expenseFilters:
                    ExpenseFiltersView(filters: $expenseFilters)
                case .manualExpense:
                    ExpenseEditor(currency: store.currency)
                }
            }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            do {
                try await store.reload()
                store.refreshReminders()
                refreshSharedImports()
            } catch {
                if !Task.isCancelled { refreshProblem = message(for: error) }
            }
        }
        .problemAlert($refreshProblem)
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in store.refreshReminders() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in store.refreshReminders() }
        .onChange(of: delegate.billID, initial: true) {
            guard let id = delegate.billID else { return }
            delegate.billID = nil
            sheet = nil
            tab = .bills
            if store.ledger.bills.contains(where: { $0.id == id }) { billsPath = [.bill(id)] }
            else { billsPath = []; missingBill = true }
        }
        .alert(tr("La factura ya no está disponible"), isPresented: $missingBill) {
            Button(tr("Aceptar"), role: .cancel) {}
        }
    }

    private var importButton: some View {
        Button(tr("Importar documento"), systemImage: "doc.badge.plus") { sheet = .importAnyDocument }
            .tint(.ledgerAccent)
    }

    private func refreshSharedImports(presentNew: Bool = true) {
        guard let entries = try? SharedImportInbox.current().entries() else { return }
        sharedEntries = entries
        guard presentNew, phase == .active, sheet == nil, entries.contains(where: { !seenShares.contains($0.id) }) else { return }
        seenShares = Set(entries.map(\.id))
        firstSharedEntry = entries.count == 1 ? entries.first : nil
        sheet = .sharedInbox
    }
}

extension View {
    func recordDestinations() -> some View {
        navigationDestination(for: RecordRoute.self) { route in
            switch route {
            case .bill(let id): BillDetail(id: id)
            case .expense(let id): ExpenseDetail(id: id)
            }
        }
    }
}
#endif
