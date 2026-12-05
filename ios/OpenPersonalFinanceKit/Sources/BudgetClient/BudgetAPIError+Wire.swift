import Connect
import Domain
import Foundation

extension BudgetAPIError {
    init(connectError error: ConnectError) {
        // URLSession maps TLS and DNS errors outside Connect's hardcoded list to .unknown.
        if let urlError = error.exception as? URLError, urlError.code != .cancelled {
            self = .unreachable(error.message ?? urlError.localizedDescription)
            return
        }

        let detail = error.message ?? error.exception?.localizedDescription ?? error.code.name
        switch error.code {
        case .unauthenticated:
            self = .unauthenticated
        case .notFound:
            self = .notFound
        case .failedPrecondition:
            self = .failedPrecondition
        case .aborted:
            self = .aborted
        case .invalidArgument:
            self = .invalidArgument
        case .unimplemented:
            self = .unimplemented
        case .unavailable, .deadlineExceeded:
            self = .unreachable(detail)
        default:
            self = .other(detail)
        }
    }
}
