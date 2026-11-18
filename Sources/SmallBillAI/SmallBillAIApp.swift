#if os(iOS)
import SmallBillCore
import SwiftUI
import UserNotifications

@main
struct SmallBillAIApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var delegate
    @State private var store: AppStore?

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    RootView(delegate: delegate)
                        .environment(store)
                } else {
                    ContentUnavailableView {
                        Label(tr("No se pudo abrir SmallBill AI"), systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text(tr("Revisá el espacio disponible en el iPhone y volvé a intentar."))
                    } actions: {
                        Button(tr("Reintentar"), action: openStore)
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "es_AR"))
            .tint(Color(red: 0.02, green: 0.48, blue: 0.41))
            .task { if store == nil { openStore() } }
        }
    }

    private func openStore() {
        store = try? AppStore(repository: SwiftDataRepository())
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
    case manualExpense

    var id: String {
        switch self {
        case .importAnyDocument: "import"
        case .importDocument(let kind): kind.rawValue
        case .sharedInbox: "shared-inbox"
        case .manualExpense: "manual-expense"
        }
    }
}

struct RootView: View {
    private enum Tab: Hashable { case home, bills, expenses, settings }

    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @ObservedObject var delegate: NotificationDelegate
    @State private var tab = Tab.home
    @State private var billsPath = [RecordRoute]()
    @State private var sheet: SheetRoute?
    @State private var missingBill = false
    @State private var sharedEntries = [SharedImportInbox.Entry]()
    @State private var seenShares = Set<UUID>()
    @State private var firstSharedEntry: SharedImportInbox.Entry?

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeView { sheet = $0 }
                    .toolbar {
                        if !sharedEntries.isEmpty {
                            Button(tr("Documentos compartidos"), systemImage: "tray.and.arrow.down") {
                                firstSharedEntry = nil
                                sheet = .sharedInbox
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
                ExpensesView { sheet = $0 }
                    .recordDestinations()
            }
            .tabItem { Label(tr("Gastos"), systemImage: "creditcard") }
            .tag(Tab.expenses)

            NavigationStack { SettingsView(onDeleteAll: { refreshSharedImports(presentNew: false) }) }
                .tabItem { Label(tr("Ajustes"), systemImage: "gearshape") }
                .tag(Tab.settings)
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
                case .manualExpense:
                    ExpenseEditor(currency: store.currency)
                }
            }
        }
        .onChange(of: phase, initial: true) {
            guard phase == .active else { return }
            store.refreshReminders()
            refreshSharedImports()
        }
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
