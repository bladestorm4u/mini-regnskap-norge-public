import AppKit
import MiniRegnskapCore

/// A user-reviewable message. This type has no send operation.
struct InvoiceEmailDraft {
    let recipient: String
    let subject: String
    let body: String
    let attachment: Data
    let filename: String

    init(recipient: String, subject: String, body: String, attachment: Data, filename: String) throws {
        let recipient = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        guard recipient.count <= 254,
              recipient.range(of: "^[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Z0-9.-]+\\.[A-Z]{2,63}$", options: [.regularExpression,.caseInsensitive]) != nil else { throw LedgerError("Kontroller mottakerens e-postadresse.") }
        guard !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, subject.count <= 300,
              !subject.contains(where: { $0.isNewline || $0 == "\0" }), !body.isEmpty, body.count <= 20_000 else { throw LedgerError("Kontroller emnet og meldingsteksten.") }
        guard attachment.starts(with: Data("%PDF".utf8)), attachment.count <= 25 * 1024 * 1024,
              filename.range(of: "^[A-Za-z0-9_-]+\\.pdf$", options: .regularExpression) != nil else { throw LedgerError("Ugyldig PDF-vedlegg.") }
        self.recipient=recipient; self.subject=subject; self.body=body; self.attachment=attachment; self.filename=filename
    }
    /// Outlook's registered .emltpl document type creates an editable message.
    /// Current Outlook for Mac drops attachments even from templates it saved
    /// itself. Keep the template body-only so it cannot imply a PDF is attached;
    /// the delivery form offers the archived PDF as a separate save action.
    func outlookTemplate() -> Data {
        let alternative="MiniRegnskap-\(UUID().uuidString)"
        func quotedPrintable(_ text:String) -> String {
            text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n").components(separatedBy:"\n").map { line in
                var encoded="",length=0
                for byte in line.utf8 {
                    let token=(byte>=33 && byte<=126 && byte != 61) ? String(UnicodeScalar(byte)) : String(format:"=%02X",byte)
                    if length+token.count>72 { encoded+="=\r\n";length=0 }
                    encoded+=token;length+=token.count
                }
                return encoded
            }.joined(separator:"\r\n")
        }
        func escaped(_ text:String) -> String {
            text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
        }
        let paragraphs=body.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n").components(separatedBy:"\n\n").map {
            "<p style=\"margin:0 0 16px;font-family:Arial,Helvetica,sans-serif;font-size:14px;font-weight:400;line-height:1.55\">\(escaped($0).replacingOccurrences(of:"\n",with:"<br>"))</p>"
        }.joined(separator:"\r\n")
        let html="<!DOCTYPE html><html><head><meta charset=\"UTF-8\"></head><body>\(paragraphs)</body></html>"
        var words:[String]=[], chunk=""
        for scalar in subject.unicodeScalars {
            let next=String(scalar)
            if (chunk+next).utf8.count > 42 { words.append("=?UTF-8?B?\(Data(chunk.utf8).base64EncodedString())?=");chunk="" }
            chunk+=next
        }
        if !chunk.isEmpty { words.append("=?UTF-8?B?\(Data(chunk.utf8).base64EncodedString())?=") }
        // A plain-text-only template loses line breaks in current Outlook.
        let lines=["To: \(recipient)","Subject: \(words.joined(separator:"\r\n "))","MIME-Version: 1.0","Content-Type: multipart/alternative; boundary=\"\(alternative)\"","",
            "--\(alternative)","Content-Type: text/plain; charset=UTF-8","Content-Transfer-Encoding: quoted-printable","",quotedPrintable(body),
            "--\(alternative)","Content-Type: text/html; charset=UTF-8","Content-Transfer-Encoding: quoted-printable","",quotedPrintable(html),"--\(alternative)--",
            ""]
        return Data(lines.joined(separator:"\r\n").utf8)
    }
}

@MainActor final class InvoiceEmailComposer {
    private var service: NSSharingService?
    static var clients: [[String:String]] {
        [("apple-mail","Apple Mail","com.apple.mail"),("outlook","Microsoft Outlook","com.microsoft.Outlook")].compactMap { id,name,bundle in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) == nil ? nil : ["id":id,"name":name]
        }
    }
    func open(_ draft: InvoiceEmailDraft, client: String) async throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("MiniRegnskap-Email/\(UUID().uuidString)",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if client == "apple-mail" {
            let url=folder.appendingPathComponent(draft.filename)
            try draft.attachment.write(to:url,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            guard let service=NSSharingService(named:.composeEmail),service.canPerform(withItems:[draft.body,url]) else { throw LedgerError("Apple Mail kan ikke åpne et e-postutkast. Konfigurer en e-postkonto eller velg et annet program.") }
            self.service=service;service.recipients=[draft.recipient];service.subject=draft.subject
            service.perform(withItems:[draft.body,url])
        } else if client == "outlook",let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.microsoft.Outlook") {
            let url=folder.appendingPathComponent(URL(fileURLWithPath:draft.filename).deletingPathExtension().lastPathComponent+".emltpl")
            try draft.outlookTemplate().write(to:url,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
                NSWorkspace.shared.open([url],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration()) { _,error in
                    if let error { continuation.resume(throwing:error) } else { continuation.resume(returning:()) }
                }
            }
        } else { throw LedgerError("E-postprogrammet er ikke tilgjengelig på denne Macen.") }
    }
}
