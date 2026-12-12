import Foundation

/// Incomplete form input, kept separately from posted records and explicit drafts.
/// Amounts are deliberately not interpreted until the user saves/posts the form.
public struct EditingSession: Codable, Equatable, Identifiable {
    public let id: UUID
    public let kind: InboxKind
    public let fields: Data
    public let attachmentPaths: [String]
    public let paymentQRCodePath: String?
    public init(id: UUID, kind: InboxKind, fields: Data, attachmentPaths: [String] = [], paymentQRCodePath: String? = nil) {
        self.id=id;self.kind=kind;self.fields=fields;self.attachmentPaths=attachmentPaths;self.paymentQRCodePath=paymentQRCodePath
    }
}

public enum EditingSessionEngine {
    public static func save(_ session: EditingSession,in state: inout LedgerState) throws {
        // A delayed autosave must never resurrect an issued or posted document.
        guard !state.documents.contains(where:{$0.id==session.id}),!state.purchases.contains(where:{$0.id==session.id}) else{return}
        try validate(session)
        state.editingSessions.removeAll{$0.id==session.id}
        state.editingSessions.append(session)
    }
    public static func validate(_ session: EditingSession) throws {
        guard session.fields.count<=512*1024,
              let json=try JSONSerialization.jsonObject(with:session.fields) as? [String:Any],
              json["editor"] is [String:Any],json["lines"] is [[String:Any]] else {
            throw LedgerError("Skjemaet kunne ikke mellomlagres.")
        }
        for path in session.attachmentPaths {try LedgerEngine.validateAttachmentPath(path)}
        if let qr=session.paymentQRCodePath {
            guard session.kind == .sale,session.attachmentPaths.contains(qr),["png","jpg","jpeg"].contains((qr as NSString).pathExtension.lowercased()) else{throw LedgerError("QR-bildet mangler i det mellomlagrede skjemaet.")}
        }
    }
    public static func validate(in state:LedgerState) throws {
        guard Set(state.editingSessions.map(\.id)).count==state.editingSessions.count else{throw LedgerError("Duplisert mellomlagret skjema.")}
        for session in state.editingSessions {try validate(session)}
    }
}
