import Foundation

public enum BudgetAccountSubType: String, CaseIterable, Equatable, Sendable {
    case appleCard = "apple_card"
    case appleCash = "apple_cash"
    case appleSavings = "apple_savings"

    public static var assetOptions: [BudgetAccountSubType] {
        [.appleCash, .appleSavings]
    }

    // FinanceKit display names use non-breaking spaces (e.g. "Apple\u{00A0}Cash"), so normalize whitespace first.
    public static func defaultAssetSubType(forDisplayName displayName: String) -> BudgetAccountSubType {
        let normalized =
            displayName
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
        return normalized.contains("savings") ? .appleSavings : .appleCash
    }
}
