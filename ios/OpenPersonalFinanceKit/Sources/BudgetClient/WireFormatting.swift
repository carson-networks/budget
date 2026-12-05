import Foundation

enum WireFormatting {
    static func unsignedDecimalString(_ amount: Decimal) -> String {
        var value = amount < 0 ? -amount : amount
        return NSDecimalString(&value, Locale(identifier: "en_US_POSIX"))
    }
}
