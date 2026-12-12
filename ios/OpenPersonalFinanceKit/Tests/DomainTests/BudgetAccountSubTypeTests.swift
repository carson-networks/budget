import Domain
import Testing

struct BudgetAccountSubTypeTests {
    @Test func rawValuesAreDisplayNames() {
        #expect(BudgetAccountSubType.appleCard.rawValue == "Credit Card")
        #expect(BudgetAccountSubType.appleCash.rawValue == "Apple Cash")
        #expect(BudgetAccountSubType.appleSavings.rawValue == "Savings")
    }
}
