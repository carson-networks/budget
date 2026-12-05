import Domain
import Foundation
import SwiftProtobuf

extension Financekit_V1_LinkAccountRequest {
    init(link: AccountLink) {
        self = .with {
            $0.financekitAccountID = link.financeKitAccountID.uuidString.lowercased()
            $0.takeOver = link.takeOver
            switch link.target {
            case .newAccount(let new):
                $0.newAccount = .with {
                    $0.name = new.name
                    $0.type = new.type.wire
                    $0.subType = new.subType.rawValue
                    $0.currencyCode = new.currencyCode
                    $0.institutionName = new.institutionName
                }
            case .existingAccount(let existingID):
                $0.existingAccountID = existingID.uuidString.lowercased()
            }
        }
    }
}
