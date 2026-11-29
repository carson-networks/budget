import Foundation

public struct ValidatedEndpoint: Equatable, Sendable {
    public let url: URL
    public let missingAPISuffix: Bool

    public init(url: URL, missingAPISuffix: Bool) {
        self.url = url
        self.missingAPISuffix = missingAPISuffix
    }
}

public enum EndpointValidationError: Error, Equatable, Sendable {
    case empty
    case invalidURL
    case httpsRequired
}

public enum EndpointURL {
    public static var allowsLocalhostHTTPByDefault: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    public static func validate(
        _ raw: String,
        allowLocalhostHTTP: Bool = allowsLocalhostHTTPByDefault
    ) -> Result<ValidatedEndpoint, EndpointValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.empty)
        }
        guard var components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(),
            let host = components.host?.lowercased(),
            !host.isEmpty
        else {
            return .failure(.invalidURL)
        }

        switch scheme {
        case "https":
            break
        case "http":
            guard allowLocalhostHTTP, host == "localhost" else {
                return .failure(.httpsRequired)
            }
        default:
            return .failure(.httpsRequired)
        }

        components.scheme = scheme
        components.host = host
        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }

        guard let normalized = components.url else {
            return .failure(.invalidURL)
        }

        let missingAPISuffix = !components.path.hasSuffix("/api")
        return .success(ValidatedEndpoint(url: normalized, missingAPISuffix: missingAPISuffix))
    }
}
