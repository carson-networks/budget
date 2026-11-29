import Connect
import Foundation
import Synchronization

final class StubHTTPClient: HTTPClientInterface, Sendable {
    private struct State: Sendable {
        var requests: [HTTPRequest<Data?>] = []
        var nextResponse: HTTPResponse
    }

    private let state: Mutex<State>

    init(response: HTTPResponse) {
        state = Mutex(State(nextResponse: response))
    }

    var requests: [HTTPRequest<Data?>] {
        state.withLock { $0.requests }
    }

    @discardableResult
    func unary(
        request: HTTPRequest<Data?>,
        onMetrics: @escaping @Sendable (HTTPMetrics) -> Void,
        onResponse: @escaping @Sendable (HTTPResponse) -> Void
    ) -> Cancelable {
        let response = state.withLock { state in
            state.requests.append(request)
            return state.nextResponse
        }
        onResponse(response)
        return Cancelable {}
    }

    func stream(
        request: HTTPRequest<Data?>,
        responseCallbacks: ResponseCallbacks
    ) -> RequestCallbacks<Data> {
        fatalError("Streaming RPCs are not used by BudgetClient")
    }
}
