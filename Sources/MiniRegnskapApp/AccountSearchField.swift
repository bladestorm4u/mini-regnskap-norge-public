import MiniRegnskapCore
import SwiftUI

func accountDisplayName(_ account: Account, companyName: String, bankAccount: String) -> String {
    guard account.code == "1920" else { return account.name }
    let digits = bankAccount.filter(\.isNumber)
    let number: String
    if digits.count == 11 {
        number = "\(digits.prefix(4)) \(digits.dropFirst(4).prefix(2)) \(digits.suffix(5))"
    } else {
        number = bankAccount.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let name = companyName.trimmingCharacters(in: .whitespacesAndNewlines)
    let accountName = name.isEmpty ? account.name : name
    return "\(accountName)\(number.isEmpty ? "" : " (\(number))")"
}

func accountSearchDisplayText(_ account: Account, companyName: String, bankAccount: String) -> String {
    "\(account.code) · \(accountDisplayName(account, companyName: companyName, bankAccount: bankAccount))"
}

/// Inline searchable account chooser. Every match remains visible when a query is entered.
struct AccountSearchField: View {
    let title: String
    @Binding var selection: String
    let accounts: [Account]
    var favorites: [String] = []
    var bankAccount = ""
    var companyName = ""
    var onFavorite: ((String) -> Void)? = nil

    @State private var query = ""
    @State private var expanded = false
    @FocusState private var searchFocused: Bool

    private var results: [Account] { AccountSearch.filter(accounts, query: query, favorites: favorites) }
    private var favoriteSet: Set<String> { Set(favorites) }
    private var selectedAccount: Account? { accounts.first { $0.code == selection } }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(LocalizedStringKey(title)).font(AppTypography.caption.weight(.medium))
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                if expanded {
                    TextField("Søk på kontonummer eller navn", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit { if let first = results.first { choose(first) } }
                } else {
                    Button(action: beginSearch) {
                        Text(selectedAccount.map(displayLabel) ?? "Søk på kontonummer eller navn")
                            .foregroundStyle(selectedAccount == nil ? Color.secondary : Color.primary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(selectedAccount.map(displayLabel) ?? "Søk på kontonummer eller navn")
                }
                Button {
                    if expanded {
                        expanded = false
                        query = ""
                        searchFocused = false
                    } else {
                        beginSearch()
                    }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }.buttonStyle(.plain).accessibilityLabel("Vis kontoer")
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))

            if selectedAccount == nil {
                Text("Velg konto før du lagrer")
                    .font(AppTypography.caption).foregroundStyle(.orange)
            }

            if expanded {
                VStack(alignment: .leading, spacing: 0) {
                    if results.isEmpty {
                        Text("Ingen kontoer matcher søket")
                            .foregroundStyle(.secondary).padding(12)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                if results.contains(where: { favoriteSet.contains($0.code) }) {
                                    Text("Favoritter").font(AppTypography.caption.weight(.semibold))
                                        .foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 8)
                                }
                                ForEach(results) { account in
                                    if !favoriteSet.contains(account.code),
                                       results.first(where: { !favoriteSet.contains($0.code) })?.code == account.code,
                                       results.contains(where: { favoriteSet.contains($0.code) }) {
                                        Text("Andre kontoer").font(AppTypography.caption.weight(.semibold))
                                            .foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 8)
                                    }
                                    HStack(spacing: 7) {
                                        Button { choose(account) } label: {
                                            HStack(spacing: 8) {
                                                Text(account.code).monospacedDigit().fontWeight(.medium)
                                                Text(displayName(account)).multilineTextAlignment(.leading)
                                                Spacer(minLength: 0)
                                                if account.code == selection { Image(systemName: "checkmark") }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                        if let onFavorite {
                                            Button { onFavorite(account.code) } label: {
                                                Image(systemName: favoriteSet.contains(account.code) ? "star.fill" : "star")
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(favoriteSet.contains(account.code) ? Color.orange : Color.secondary)
                                            .accessibilityLabel(favoriteSet.contains(account.code) ? "Fjern fra favoritter" : "Legg til favoritter")
                                        }
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    if account.id != results.last?.id { Divider() }
                                }
                            }
                        }
                        .frame(maxHeight: 230)
                    }
                }
                .background(.background, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary))
            }
        }
        .onChange(of: searchFocused) { _, focused in
            if focused {
                beginSearch()
            } else if expanded {
                query = ""
                expanded = false
            }
        }
    }

    private func displayLabel(_ account: Account) -> String {
        accountSearchDisplayText(account, companyName: companyName, bankAccount: bankAccount)
    }
    private func displayName(_ account: Account) -> String {
        accountDisplayName(account, companyName: companyName, bankAccount: bankAccount)
    }

    private func choose(_ account: Account) {
        selection = account.code
        query = ""
        searchFocused = false
        expanded = false
    }

    private func beginSearch() {
        query = ""
        expanded = true
        searchFocused = true
    }
}
