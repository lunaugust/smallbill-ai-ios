#if os(iOS)
import SmallBillImport
import SmallBillCore
import SwiftUI

struct SettingsView: View {
    var onDeleteAll: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var offsets = ""
    @State private var delete = false
    @State private var problem: String?

    var body: some View {
        @Bindable var settings = store
        Form {
            Section(tr("Preferencias")) {
                Picker(tr("Moneda predeterminada"), selection: $settings.currency) {
                    ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledContent(tr("Idioma"), value: tr("Español (Argentina)"))
                NavigationLink(tr("Categorías")) { CategoriesView() }
            }
            Section(tr("Recordatorios")) {
                Toggle(tr("Recordatorios de vencimiento"), isOn: $settings.reminders.enabled)
                DatePicker(tr("Hora local"), selection: reminderTime, displayedComponents: .hourAndMinute)
                TextField(tr("Días de anticipación"), text: $offsets)
                    .keyboardType(.numbersAndPunctuation)
                    .accessibilityLabel(tr("Días de anticipación"))
                Button(tr("Guardar días"), action: saveOffsets)
                Text(tr("Separá los días con comas. El cero corresponde al día del vencimiento."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                LabeledContent(tr("Permiso de notificaciones"), value: authorization)
                if store.authorization == .notDetermined, store.reminders.enabled {
                    Button(tr("Activar notificaciones")) { Task { await store.requestNotifications() } }
                } else if store.authorization == .denied {
                    Button(tr("Abrir Ajustes del iPhone")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                if store.notificationError {
                    Notice(text: tr("No pudimos actualizar los recordatorios. Se volverá a intentar al abrir la app."))
                }
            }
            Section(tr("Privacidad")) {
                Text(tr("Tus documentos, gastos y facturas se procesan y guardan en el iPhone. SmallBill AI no los envía a ningún servidor."))
                Text(tr("Si el iPhone hace copias de seguridad, pueden incluir los documentos y datos guardados por la app."))
                    .foregroundStyle(.secondary)
                if store.attachmentCleanupError {
                    Notice(text: tr("Quedaron archivos pendientes de eliminar. Volvé a intentar."))
                }
                Button(tr("Borrar todos los datos"), role: .destructive) { delete = true }
            }
        }
        .navigationTitle(tr("Ajustes"))
        .onAppear { offsets = store.reminders.offsets.map(String.init).joined(separator: ", ") }
        .confirmationDialog(tr("¿Borrar todos los datos?"), isPresented: $delete, titleVisibility: .visible) {
            Button(tr("Borrar todos los datos"), role: .destructive) {
                do {
                    try store.deleteAll()
                    onDeleteAll()
                    offsets = store.reminders.offsets.map(String.init).joined(separator: ", ")
                } catch { problem = message(for: error) }
            }
        } message: {
            Text(tr("Se eliminarán las facturas, los gastos, los documentos, las categorías personalizadas y los recordatorios."))
        }
        .problemAlert($problem)
    }

    private var authorization: String {
        if store.canNotify { return tr("Autorizado") }
        if store.authorization == .denied { return tr("Denegado") }
        return tr("Sin solicitar")
    }

    private var reminderTime: Binding<Date> {
        Binding(get: {
            LocalDate().date(hour: store.reminders.hour, minute: store.reminders.minute)
        }, set: { value in
            let components = LocalDate.calendar().dateComponents([.hour, .minute], from: value)
            var settings = store.reminders
            settings.hour = components.hour ?? 9
            settings.minute = components.minute ?? 0
            store.reminders = settings
        })
    }

    private func saveOffsets() {
        let pieces = offsets.split(separator: ",", omittingEmptySubsequences: false)
        let values = pieces.compactMap { Int(String($0).trimmed) }
        guard !values.isEmpty, values.count == pieces.count, values.allSatisfy({ (0...365).contains($0) }) else {
            problem = tr("Ingresá días entre 0 y 365, separados por comas.")
            return
        }
        store.reminders.offsets = Array(Set(values)).sorted(by: >)
        offsets = store.reminders.offsets.map(String.init).joined(separator: ", ")
    }
}

private struct CategoriesView: View {
    @Environment(AppStore.self) private var store
    @State private var selected: SmallBillCore.Category?
    @State private var name = ""
    @State private var editing = false
    @State private var problem: String?

    var body: some View {
        List(store.ledger.categories) { category in
            Button {
                selected = category
                name = category.name
                editing = true
            } label: {
                Label(category.name, systemImage: category.icon)
                    .foregroundStyle(.primary)
            }
        }
        .navigationTitle(tr("Categorías"))
        .toolbar {
            Button {
                selected = nil
                name = ""
                editing = true
            } label: { Image(systemName: "plus") }
            .accessibilityLabel(tr("Agregar categoría"))
        }
        .alert(selected == nil ? tr("Nueva categoría") : tr("Editar categoría"), isPresented: $editing) {
            TextField(tr("Nombre"), text: $name)
            Button(tr("Guardar"), action: save)
            Button(tr("Cancelar"), role: .cancel) {}
        }
        .problemAlert($problem)
    }

    private func save() {
        let value = name.trimmed
        guard !value.isEmpty, !store.ledger.categories.contains(where: {
            $0.id != selected?.id && $0.name.merchantKey == value.merchantKey
        }) else { problem = tr("Ingresá un nombre de categoría nuevo."); return }
        do {
            try store.change { ledger in
                if let selected, let index = ledger.categories.firstIndex(where: { $0.id == selected.id }) {
                    ledger.categories[index].name = value
                } else {
                    ledger.categories.append(SmallBillCore.Category(name: value))
                }
            }
        } catch { problem = message(for: error) }
    }
}
#endif
