import Foundation

public struct ServerSettings: Equatable, Sendable {
    public let endpoint: URL
    public let apiKey: String

    public init(endpoint: URL, apiKey: String) {
        self.endpoint = endpoint
        self.apiKey = apiKey
    }
}
