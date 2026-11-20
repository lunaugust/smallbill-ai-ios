#if os(iOS)
import SmallBillCore
import SmallBillImport
import SwiftUI

struct BillEditor: View {
    var original: Bill?
    let currency: Currency
    var didSave: (() -> Void)?

    var body: some View {
        AppRecordEditor(kind: original?.cardStatement == nil ? .bill : .cardStatement, currency: currency, bill: original, didSave: didSave)
    }
}

struct ExpenseEditor: View {
    var original: Expense?
    let currency: Currency
    var didSave: (() -> Void)?

    var body: some View {
        AppRecordEditor(kind: .receipt, currency: currency, expense: original, didSave: didSave)
    }
}

struct AppRecordEditor: View {
    @Environment(AppStore.self) private var store
    let kind: DocumentKind
    let currency: Currency
    var bill: Bill?
    var expense: Expense?
    var review: ReviewedDocument?
    var didSave: (() -> Void)?
    var onCancel: (() -> Void)?
    var onChangeKind: ((DocumentKind) -> Void)?
    @State private var openDuplicate: RecordRoute?

    var body: some View {
        RecordEditor(
            kind: kind, currency: currency, ledger: store.ledger, change: store.change,
            bill: bill, expense: expense, review: review, didSave: didSave,
            onCancel: onCancel, onChangeKind: onChangeKind,
            onOpenDuplicate: { match in
                switch match {
                case .bill(let id): openDuplicate = .bill(id)
                case .expense(let id): openDuplicate = .expense(id)
                }
            },
            requestNotifications: store.reminders.enabled && store.authorization == .notDetermined
                ? { await store.requestNotifications() } : nil
        )
        .navigationDestination(item: $openDuplicate) { route in
            switch route {
            case .bill(let id): BillDetail(id: id)
            case .expense(let id): ExpenseDetail(id: id)
            }
        }
    }
}
#endif
