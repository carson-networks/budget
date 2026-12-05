import Domain
import Foundation

package enum WalletSample {
    package static let appleCardID = uuid("11111111-1111-4111-8111-111111111111")
    package static let savingsID = uuid("12222222-2222-4222-8222-222222222222")

    package static let accounts: [WalletAccount] = [
        WalletAccount(
            id: appleCardID,
            displayName: "Apple Card",
            institutionName: "Goldman Sachs",
            kind: .liability,
            currencyCode: "USD",
            creditLimit: Decimal(10_000)
        ),
        WalletAccount(
            id: savingsID,
            displayName: "Savings",
            institutionName: "Goldman Sachs",
            kind: .asset,
            currencyCode: "USD"
        ),
    ]

    package static let balances: [UUID: WalletBalance] = [
        appleCardID: WalletBalance(
            id: uuid("21111111-1111-4111-8111-111111111111"),
            accountID: appleCardID,
            currencyCode: "USD",
            available: WalletBalance.Entry(
                amount: decimal("9884.15"),
                creditDebitIndicator: .debit,
                asOfDate: date(2026, 11, 17, 12, 0)
            ),
            booked: WalletBalance.Entry(
                amount: decimal("73.75"),
                creditDebitIndicator: .debit,
                asOfDate: date(2026, 11, 17, 12, 0)
            )
        ),
        savingsID: WalletBalance(
            id: uuid("22222222-2222-4222-8222-222222222222"),
            accountID: savingsID,
            currencyCode: "USD",
            available: WalletBalance.Entry(
                amount: decimal("4500.00"),
                creditDebitIndicator: .credit,
                asOfDate: date(2026, 11, 15, 12, 0)
            ),
            booked: WalletBalance.Entry(
                amount: decimal("4500.00"),
                creditDebitIndicator: .credit,
                asOfDate: date(2026, 11, 15, 12, 0)
            )
        ),
    ]

    package static let transactions: [UUID: [WalletTransaction]] = [
        appleCardID: [
            traderJoes,
            targetReturn,
            blueBottlePending,
            grandHotelAuthorized,
            cornerCafePending,
        ],
        savingsID: [savingsDeposit],
    ]

    package static let transactionChunks: [UUID: [WalletTransactionChunk]] = [
        appleCardID: [
            WalletTransactionChunk(
                inserted: [
                    traderJoes,
                    targetReturn,
                    blueBottlePending,
                    grandHotelAuthorized,
                    cornerCafePending,
                ],
                newToken: Data()
            ),
            WalletTransactionChunk(
                inserted: [wholeFoodsPending],
                updated: [blueBottleBooked, grandHotelRejected],
                deleted: [cornerCafePending.id],
                newToken: Data()
            ),
        ],
        savingsID: [
            WalletTransactionChunk(
                inserted: [savingsDeposit],
                newToken: Data()
            )
        ],
    ]

    private static let traderJoes = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111101"),
        accountID: appleCardID,
        amount: decimal("84.25"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "Trader Joe's",
        originalTransactionDescription: "TRADER JOES #104",
        merchantName: "Trader Joe's",
        merchantCategoryCode: 5411,
        transactionType: .pointOfSale,
        status: .booked,
        transactionDate: date(2026, 11, 13, 18, 20),
        postedDate: date(2026, 11, 14, 8, 0)
    )

    private static let targetReturn = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111102"),
        accountID: appleCardID,
        amount: decimal("25.00"),
        currencyCode: "USD",
        creditDebitIndicator: .credit,
        transactionDescription: "Target Return",
        originalTransactionDescription: "TARGET T-2104 REFUND",
        merchantName: "Target",
        merchantCategoryCode: 5310,
        transactionType: .refund,
        status: .booked,
        transactionDate: date(2026, 11, 14, 15, 10),
        postedDate: date(2026, 11, 15, 6, 0)
    )

    private static let blueBottlePending = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111103"),
        accountID: appleCardID,
        amount: decimal("14.50"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "Blue Bottle Coffee",
        originalTransactionDescription: "SQ *BLUE BOTTLE COFFEE",
        merchantName: "Blue Bottle Coffee",
        merchantCategoryCode: 5814,
        transactionType: .pointOfSale,
        status: .pending,
        transactionDate: date(2026, 11, 15, 9, 15)
    )

    private static let blueBottleBooked = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111103"),
        accountID: appleCardID,
        amount: decimal("14.50"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "Blue Bottle Coffee",
        originalTransactionDescription: "SQ *BLUE BOTTLE COFFEE",
        merchantName: "Blue Bottle Coffee",
        merchantCategoryCode: 5814,
        transactionType: .pointOfSale,
        status: .booked,
        transactionDate: date(2026, 11, 15, 9, 15),
        postedDate: date(2026, 11, 17, 8, 0)
    )

    private static let grandHotelAuthorized = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111104"),
        accountID: appleCardID,
        amount: decimal("50.00"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "Grand Hotel Hold",
        originalTransactionDescription: "GRAND HOTEL AUTH HOLD",
        merchantName: "Grand Hotel",
        merchantCategoryCode: 7011,
        transactionType: .pointOfSale,
        status: .authorized,
        transactionDate: date(2026, 11, 15, 10, 0)
    )

    private static let grandHotelRejected = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111104"),
        accountID: appleCardID,
        amount: decimal("50.00"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "Grand Hotel Hold",
        originalTransactionDescription: "GRAND HOTEL AUTH HOLD",
        merchantName: "Grand Hotel",
        merchantCategoryCode: 7011,
        transactionType: .pointOfSale,
        status: .rejected,
        transactionDate: date(2026, 11, 15, 10, 0)
    )

    private static let cornerCafePending = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111105"),
        accountID: appleCardID,
        amount: decimal("11.89"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "TEMP AUTH *CORNER CAFE",
        originalTransactionDescription: "TEMP AUTH *CORNER CAFE 11/15",
        transactionType: .pointOfSale,
        status: .pending,
        transactionDate: date(2026, 11, 15, 11, 0)
    )

    private static let wholeFoodsPending = WalletTransaction(
        id: uuid("31111111-1111-4111-8111-111111111106"),
        accountID: appleCardID,
        amount: decimal("42.10"),
        currencyCode: "USD",
        creditDebitIndicator: .debit,
        transactionDescription: "Whole Foods Market",
        originalTransactionDescription: "WHOLEFDS MKT #10234",
        merchantName: "Whole Foods Market",
        merchantCategoryCode: 5411,
        transactionType: .pointOfSale,
        status: .pending,
        transactionDate: date(2026, 11, 16, 17, 30)
    )

    private static let savingsDeposit = WalletTransaction(
        id: uuid("32222222-2222-4222-8222-222222222201"),
        accountID: savingsID,
        amount: decimal("500.00"),
        currencyCode: "USD",
        creditDebitIndicator: .credit,
        transactionDescription: "Transfer from Apple Cash",
        originalTransactionDescription: "ACH DEPOSIT APPLE CASH",
        transactionType: .deposit,
        status: .booked,
        transactionDate: date(2026, 11, 12, 16, 0),
        postedDate: date(2026, 11, 13, 8, 0)
    )

    private static func uuid(_ raw: String) -> UUID {
        UUID(uuidString: raw) ?? UUID()
    }

    private static func decimal(_ raw: String) -> Decimal {
        Decimal(string: raw) ?? .zero
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}
