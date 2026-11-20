import Foundation

package enum ImportDuplicate: Error, Equatable {
    case bill(UUID)
    case expense(UUID)
}

extension Ledger {
    package func checkImport(of bill: Bill, hash: String, anyKind: Bool) throws {
        if let match = duplicate(of: bill, hash: hash) { throw ImportDuplicate.bill(match.id) }
        if anyKind, let match = duplicateReceipt(hash: hash) { throw ImportDuplicate.expense(match.id) }
    }

    package func checkReceiptImport(hash: String, anyKind: Bool) throws {
        if let match = duplicateReceipt(hash: hash) { throw ImportDuplicate.expense(match.id) }
        if anyKind {
            let matchingFiles = Set(attachments.filter { $0.sha256 == hash }.map(\.id))
            if let match = bills.first(where: { $0.attachmentID.map(matchingFiles.contains) == true }) {
                throw ImportDuplicate.bill(match.id)
            }
        }
    }

    // The caller holds the repository lock throughout this operation.
    package mutating func commitChange(
        _ change: (inout Ledger) throws -> Void,
        writeOriginal: () throws -> Void,
        commit: (Ledger) throws -> Void
    ) throws {
        var next = self
        try change(&next)
        next.pruneAttachments()
        try writeOriginal()
        try commit(next)
        self = next
    }
}
