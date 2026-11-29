import Domain
import Foundation

public actor FakeServerConnection: ServerConnecting {
    public struct TestCall: Equatable, Sendable {
        public let endpoint: URL
        public let apiKey: String

        public init(endpoint: URL, apiKey: String) {
            self.endpoint = endpoint
            self.apiKey = apiKey
        }
    }

    private var saved: ServerSettings?
    private var statusResult: Result<ServerStatus?, any Error>
    private var testResult: ConnectionTestResult
    package private(set) var testCalls: [TestCall] = []
    private var loadError: (any Error)?
    private var saveError: (any Error)?

    public init(
        settings: ServerSettings? = nil,
        statusResult: Result<ServerStatus?, any Error> = .success(nil),
        testResult: ConnectionTestResult = .unimplemented
    ) {
        saved = settings
        self.statusResult = statusResult
        self.testResult = testResult
    }

    public func settings() throws -> ServerSettings? {
        if let loadError { throw loadError }
        return saved
    }

    public func save(_ settings: ServerSettings) throws {
        if let saveError { throw saveError }
        saved = settings
    }

    public func status() throws -> ServerStatus? {
        try statusResult.get()
    }

    public func testConnection(endpoint: URL, apiKey: String) -> ConnectionTestResult {
        testCalls.append(TestCall(endpoint: endpoint, apiKey: apiKey))
        return testResult
    }

    package func setStatusResult(_ result: Result<ServerStatus?, any Error>) {
        statusResult = result
    }

    package func setTestResult(_ result: ConnectionTestResult) {
        testResult = result
    }

    package func setLoadError(_ error: (any Error)?) {
        loadError = error
    }

    package func setSaveError(_ error: (any Error)?) {
        saveError = error
    }
}
