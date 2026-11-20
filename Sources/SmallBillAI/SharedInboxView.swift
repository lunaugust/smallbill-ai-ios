#if os(iOS)
import SmallBillImport
import SmallBillCore
import SwiftUI

struct SharedInboxView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var entries: [SharedImportInbox.Entry]
    let initialEntry: SharedImportInbox.Entry?
    @State private var selected: SharedImportInbox.Entry?
    @State private var discard: SharedImportInbox.Entry?
    @State private var started = false
    @State private var problem: String?

    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView(tr("No hay documentos compartidos"), systemImage: "tray")
            } else {
                ForEach(entries) { entry in
                    Button {
                        selected = entry
                    } label: {
                        Label(entry.name, systemImage: "doc")
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .swipeActions {
                        Button(tr("Eliminar"), role: .destructive) { discard = entry }
                    }
                }
            }
        }
        .navigationTitle(tr("Documentos compartidos"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Cerrar")) { dismiss() } }
        }
        .navigationDestination(item: $selected) { entry in
            ImportView(kind: .bill, sharedEntry: entry, onSharedSave: {
                selected = nil
                remove(entry)
                if entries.isEmpty { dismiss() }
            })
        }
        .task {
            guard !started else { return }
            started = true
            selected = initialEntry
        }
        .confirmationDialog(tr("¿Eliminar documento compartido?"), isPresented: Binding(get: {
            discard != nil
        }, set: { if !$0 { discard = nil } }), presenting: discard) { entry in
            Button(tr("Eliminar"), role: .destructive) { remove(entry) }
        }
        .problemAlert($problem)
    }

    private func remove(_ entry: SharedImportInbox.Entry) {
        do {
            try SharedImportInbox.current().remove(entry.id)
            entries.removeAll { $0.id == entry.id }
        } catch {
            problem = tr("No pudimos eliminar el documento compartido.")
        }
    }
}
#endif
