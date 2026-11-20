#if os(iOS)
import SmallBillCore
import SmallBillImport
import SwiftUI

@MainActor @Observable
final class ARQQuoteStore {
    private(set) var quote: ARQQuote?
    private(set) var failed = false
    private(set) var fetching = false
    private var lastAttempt: ContinuousClock.Instant?
    private let endpoint = URL(string: "https://api.arqfinance.com/v1/tickers?currencies=ARS")!

    func watch() async {
        while !Task.isCancelled {
            if lastAttempt.map({ $0.duration(to: .now) >= .seconds(15) }) ?? true {
                await refresh()
            }
            // Overlapping views share the same request and refresh deadline.
            let next = (lastAttempt ?? .now).advanced(by: .seconds(15))
            do { try await Task.sleep(until: max(next, .now.advanced(by: .seconds(1))), clock: .continuous) }
            catch { return }
        }
    }

    func refresh() async {
        guard !fetching, !Task.isCancelled else { return }
        fetching = true
        lastAttempt = .now
        defer { fetching = false }
        do {
            let request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            quote = try ARQQuote.decode(data)
            failed = false
        } catch {
            if Task.isCancelled { lastAttempt = nil }
            else { failed = true }
        }
    }
}

struct USDCConversion: View {
    @Environment(ARQQuoteStore.self) private var rates
    @Environment(\.scenePhase) private var phase
    let pesos: Decimal
    var includesOverdue = false
    private let locale = Locale(identifier: "es_AR")

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let quote = rates.quote, let usdc = quote.usdcNeeded(forPesos: pesos) {
                LedgerLine(title: tr("USDC a convertir"), value: usdc.formatted(.number.locale(locale).precision(.fractionLength(2))) + " USDC")
                    .font(.body)
                if includesOverdue {
                    Text(tr("Incluye facturas vencidas por su importe original."))
                }
                let bid = quote.bid.formatted(.number.locale(locale).precision(.fractionLength(0...38)))
                let time = quote.date.formatted(.dateTime.day().month().hour().minute().second().locale(locale))
                Text(String(format: tr("ARQ · 1 USDC = %@ ARS · %@"), bid, time))
                TimelineView(.explicit([.distantPast, quote.date.addingTimeInterval(61)])) { _ in
                    if rates.failed || quote.isStale(at: .now) {
                        Text(tr("Cotización anterior"))
                        retry
                    }
                }
            } else if rates.failed || rates.quote != nil {
                Text(tr("Cotización no disponible"))
                retry
            } else {
                Text(tr("Consultando cotización de ARQ…"))
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .task(id: phase) {
            if phase == .active { await rates.watch() }
        }
    }

    private var retry: some View {
        Button(tr("Actualizar")) { Task { await rates.refresh() } }
            .buttonStyle(.borderless)
            .disabled(rates.fetching)
    }
}
#endif
