import Foundation
import MiniRegnskapCore
import SwiftUI

struct DocumentInboxView: View {
    @EnvironmentObject private var store: AppStore
    let kind: InboxKind
    let process: (InboxDocument) -> Void
    @State private var dropTargeted = false
    @State private var error: String?

    private var waiting: [InboxDocument] { store.state.inboxDocuments.filter { $0.kind == kind } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dokumenter til behandling").font(AppTypography.rowTitle)
                    Text("Slipp flere filer samtidig. Hver fil legges i kø og kan behandles for seg.")
                        .font(AppTypography.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !waiting.isEmpty {
                    Text("\(waiting.count) venter").font(AppTypography.caption.weight(.medium))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(.quaternary.opacity(0.5), in: Capsule())
                }
            }
            FileDropZone(onChoose: {
                enqueue(store.importAttachments())
            }, onDrop: { _ in }, acceptsDrop: false, externallyTargeted: dropTargeted)
            if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            if !waiting.isEmpty {
                VStack(spacing: 0) {
                    ForEach(waiting) { item in
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text").foregroundStyle(.secondary)
                            Text(store.attachmentDisplayName(item.attachmentPath))
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button(item.processingDraftID == nil ? "Behandle" : "Fortsett") { process(item) }.buttonStyle(.bordered)
                        }.padding(.vertical, 8)
                        if item.id != waiting.last?.id { Divider() }
                    }
                }.padding(.horizontal, 12)
                    .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .onDrop(of: fileDropTypeIdentifiers, isTargeted: $dropTargeted) { providers in
            guard !providers.isEmpty else { return false }
            loadDroppedFiles(providers) { urls in enqueue(store.importAttachments(from: urls)) }
            return true
        }
    }

    private func enqueue(_ paths: [String]) {
        guard !paths.isEmpty else {
            error = store.errorMessage ?? "Fant ingen støttede PDF- eller bildefiler."
            store.errorMessage = nil
            return
        }
        if store.perform({ try DocumentInboxEngine.enqueue(paths, kind: kind, in: &$0) }) {
            error = store.errorMessage
        } else {
            error = store.errorMessage
        }
        store.errorMessage = nil
    }
}
