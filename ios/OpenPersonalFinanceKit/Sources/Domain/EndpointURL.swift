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
    public static var allowsLocalHTTPByDefault: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    public static func validate(
        _ raw: String,
        allowLocalHTTP: Bool = allowsLocalHTTPByDefault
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
            guard allowLocalHTTP, isLocalHost(host) else {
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

    private static func isLocalHost(_ host: String) -> Bool {
        if isLocalHostname(host) {
            return true
        }
        guard let ipv4 = parseIPv4(host) else {
            return false
        }
        return isLoopbackIPv4(ipv4) || isPrivateIPv4(ipv4) || isLinkLocalIPv4(ipv4)
    }

    private static func isLocalHostname(_ host: String) -> Bool {
        host == "localhost" || host == "::1" || host.hasSuffix(".local")
    }

    private static func parseIPv4(_ host: String) -> (UInt8, UInt8, UInt8, UInt8)? {
        let octets = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard octets.count == 4 else { return nil }
        return (octets[0], octets[1], octets[2], octets[3])
    }

    private static func isLoopbackIPv4(_ ip: (UInt8, UInt8, UInt8, UInt8)) -> Bool {
        ip.0 == 127
    }

    private static func isPrivateIPv4(_ ip: (UInt8, UInt8, UInt8, UInt8)) -> Bool {
        ip.0 == 10
            || (ip.0 == 172 && (16...31).contains(ip.1))
            || (ip.0 == 192 && ip.1 == 168)
    }

    private static func isLinkLocalIPv4(_ ip: (UInt8, UInt8, UInt8, UInt8)) -> Bool {
        ip.0 == 169 && ip.1 == 254
    }
}
