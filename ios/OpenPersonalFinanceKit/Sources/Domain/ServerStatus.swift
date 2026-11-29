public struct ServerStatus: Equatable, Sendable {
    public let keyName: String
    public let serverVersion: String

    public init(keyName: String, serverVersion: String) {
        self.keyName = keyName
        self.serverVersion = serverVersion
    }
}
