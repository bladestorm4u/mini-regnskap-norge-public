import Foundation

public enum InboxKind: String, Codable { case purchase, sale }

/// One file per queue item, so a multi-file drop can be handled one document at a time.
public struct InboxDocument: Codable, Equatable, Identifiable {
    public let id: UUID
    public let kind: InboxKind
    public let attachmentPath: String
    public let addedOn: String
    /// The draft linked to this queued document while it is being completed.
    /// The inbox item stays pending until the draft is successfully registered.
    public var processingDraftID: UUID?
    public init(id: UUID = UUID(), kind: InboxKind, attachmentPath: String, addedOn: String = DateOnly.today,
                processingDraftID: UUID? = nil) {
        self.id = id; self.kind = kind; self.attachmentPath = attachmentPath; self.addedOn = addedOn
        self.processingDraftID = processingDraftID
    }
}

public enum DocumentInboxEngine {
    public static func enqueue(_ paths: [String], kind: InboxKind, in state: inout LedgerState) throws {
        guard !paths.isEmpty else { throw LedgerError("Velg minst én PDF- eller bildefil.") }
        guard Set(paths).count == paths.count else { throw LedgerError("Den samme filen er valgt flere ganger.") }
        for path in paths {
            try LedgerEngine.validateAttachmentPath(path)
            guard !state.inboxDocuments.contains(where: { $0.attachmentPath == path }) else {
                throw LedgerError("Filen ligger allerede i dokumentkøen.")
            }
        }
        state.inboxDocuments.append(contentsOf: paths.map { InboxDocument(kind: kind, attachmentPath: $0) })
    }

    @discardableResult public static func startPurchase(_ id: UUID, in state: inout LedgerState) throws -> PurchaseDraft {
        guard let index = state.inboxDocuments.firstIndex(where: { $0.id == id && $0.kind == .purchase }) else {
            throw LedgerError("Kjøpsdokumentet finnes ikke lenger i køen.")
        }
        if let draftID = state.inboxDocuments[index].processingDraftID,
           let existing = state.purchaseDrafts.first(where: { $0.id == draftID }) { return existing }
        let item = state.inboxDocuments[index]
        var draft = PurchaseDraft(); draft.attachmentPaths = [item.attachmentPath]
        try PurchaseEngine.saveDraft(draft, in: &state)
        state.inboxDocuments[index].processingDraftID = draft.id
        return draft
    }

    @discardableResult public static func startSale(_ id: UUID, in state: inout LedgerState) throws -> InvoiceDraft {
        guard let index = state.inboxDocuments.firstIndex(where: { $0.id == id && $0.kind == .sale }) else {
            throw LedgerError("Salgsdokumentet finnes ikke lenger i køen.")
        }
        if let draftID = state.inboxDocuments[index].processingDraftID,
           let existing = state.drafts.first(where: { $0.id == draftID }) { return existing }
        let item = state.inboxDocuments[index]
        var draft = InvoiceDraft(); draft.attachmentPaths = [item.attachmentPath]
        try LedgerEngine.saveDraft(draft, state: &state)
        state.inboxDocuments[index].processingDraftID = draft.id
        return draft
    }

    /// Called only after the purchase or invoice has been registered successfully.
    public static func complete(_ kind: InboxKind, draftID: UUID, in state: inout LedgerState) {
        state.inboxDocuments.removeAll { $0.kind == kind && $0.processingDraftID == draftID }
    }

    public static func pendingCount(_ kind: InboxKind, in state: LedgerState) -> Int {
        state.inboxDocuments.filter { $0.kind == kind }.count
    }

    internal static func validate(_ state: LedgerState) throws {
        guard Set(state.inboxDocuments.map(\.id)).count == state.inboxDocuments.count,
              Set(state.inboxDocuments.map(\.attachmentPath)).count == state.inboxDocuments.count else {
            throw LedgerError("Dokumentkøen inneholder duplikater.")
        }
        for document in state.inboxDocuments {
            guard DateOnly.isValid(document.addedOn) else { throw LedgerError("Dokumentkøen har en ugyldig dato.") }
            try LedgerEngine.validateAttachmentPath(document.attachmentPath)
        }
    }
}
