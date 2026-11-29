import Domain
import Foundation

extension AccountLink {
    var wireRequest: Financekit_V1_LinkAccountRequest {
        var request = Financekit_V1_LinkAccountRequest()
        request.financekitAccountID = financeKitAccountID.uuidString.lowercased()
        request.takeOver = takeOver
        switch target {
        case .new(let newAccount):
            var wireNew = Financekit_V1_NewAccount()
            wireNew.name = newAccount.name
            wireNew.type = newAccount.type.wire
            wireNew.subType = newAccount.subType.rawValue
            wireNew.currencyCode = newAccount.currencyCode
            wireNew.institutionName = newAccount.institutionName
            request.newAccount = wireNew
        case .existing(let accountID):
            request.existingAccountID = accountID
        }
        return request
    }
}
