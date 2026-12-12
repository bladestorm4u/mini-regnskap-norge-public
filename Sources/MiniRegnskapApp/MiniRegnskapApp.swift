import SwiftUI

@main
struct MiniRegnskapApp: App {
    @StateObject private var store = AppStore()
    @AppStorage("miniRegnskapLanguage") private var language = "nb"
    @AppStorage("miniRegnskapAppearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup("Mini Regnskap") {
            ReactMainView()
                .environmentObject(store)
                .frame(minWidth: 1080, minHeight: 720)
                .preferredColorScheme(AppAppearance.preferredColorScheme(for: appearance))
                .onAppear { AppAppearance.applyNativeAppearance(appearance) }
                .onChange(of: appearance) { _,value in AppAppearance.applyNativeAppearance(value) }
        }
        .defaultSize(width: 1250, height: 820)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }

        WindowGroup("Nytt kjøp", id: "purchase-editor", for: UUID.self) { $draftID in
            Group {
                if let draftID, let draft = store.purchaseDraftForWindow(draftID) {
                    PurchaseEditor(draft: draft)
                } else {
                    ContentUnavailableView("Utkastet finnes ikke", systemImage: "doc.text")
                }
            }
            .environmentObject(store)
            .environment(\.locale, Locale(identifier: language))
            .font(AppTypography.body)
            .frame(minWidth: 980, minHeight: 680)
            .preferredColorScheme(AppAppearance.preferredColorScheme(for: appearance))
        }
        .defaultSize(width: 1320, height: 900)
        .windowResizability(.automatic)

        WindowGroup("Fakturautkast", id: "invoice-draft", for: UUID.self) { $draftID in
            Group {
                if let draftID, let draft = store.invoiceDraftForWindow(draftID) {
                    DraftEditor(draft: draft)
                } else {
                    ContentUnavailableView("Utkastet finnes ikke", systemImage: "doc.text", description: Text("Lukk vinduet og åpne et fakturautkast fra Fakturaer."))
                }
            }
            .environmentObject(store)
            .environment(\.locale, Locale(identifier: language))
            .font(AppTypography.body)
            .frame(minWidth: 1040, minHeight: 650)
            .preferredColorScheme(AppAppearance.preferredColorScheme(for: appearance))
        }
        .defaultSize(width: 1320, height: 820)
        .windowResizability(.contentSize)
    }
}
