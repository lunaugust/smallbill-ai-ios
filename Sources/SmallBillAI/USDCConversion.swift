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
    private let locale = Locale(identifier: "es_AR")

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let quote = rates.quote, let usdc = quote.usdcNeeded(forPesos: pesos) {
                LedgerLine(title: tr("USDC a convertir"), value: usdc.formatted(.number.locale(locale).precision(.fractionLength(2))) + " USDC")
                    .font(.body)
            }
            ARQQuoteCaption()
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .task(id: phase) {
            if phase == .active { await rates.watch() }
        }
    }
}

struct ARQQuoteCaption: View {
    @Environment(ARQQuoteStore.self) private var rates
    @State private var showsExactRate = false
    var compact = false
    private let locale = Locale(identifier: "es_AR")

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let quote = rates.quote {
                let bid = quote.bid.formatted(.number.locale(locale).precision(.fractionLength(0...38)))
                let time = quote.date.formatted(.dateTime.day().month().hour().minute().second().locale(locale))
                let exact = String(format: tr("ARQ · 1 USDC = %@ ARS · %@"), bid, time)
                if compact {
                    DisclosureGroup(isExpanded: $showsExactRate) {
                        Text(exact)
                    } label: {
                        let rounded = IncomeCurrency.ars.format(quote.bid)
                        let minute = quote.date.formatted(.dateTime.day().month().hour().minute().locale(locale))
                        Text(String(format: tr("Cotización ARQ · 1 USDC ≈ %@ ARS · %@"), rounded, minute))
                    }
                } else {
                    Text(exact)
                }
                TimelineView(.explicit([.distantPast, quote.date.addingTimeInterval(61)])) { _ in
                    if rates.failed || quote.isStale(at: .now) {
                        Text(tr("Cotización anterior"))
                        retry
                    }
                }
            } else if rates.failed {
                Text(tr("Cotización no disponible"))
                retry
            } else {
                Text(tr("Consultando cotización de ARQ…"))
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var retry: some View {
        Button(tr("Actualizar")) { Task { await rates.refresh() } }
            .buttonStyle(.borderless)
            .disabled(rates.fetching)
    }
}
#endif
