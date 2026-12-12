import Foundation

public enum AccountSearch {
    public static func filter(_ accounts: [Account], query: String, favorites: [String] = []) -> [Account] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let favoriteSet = Set(favorites)
        return accounts.filter { account in
            term.isEmpty || account.code.localizedStandardContains(term) || account.name.localizedStandardContains(term)
        }.sorted { left, right in
            let leftFavorite = favoriteSet.contains(left.code)
            let rightFavorite = favoriteSet.contains(right.code)
            if leftFavorite != rightFavorite { return leftFavorite }
            return left.code < right.code
        }
    }
}
