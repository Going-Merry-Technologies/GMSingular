import Foundation
@testable import GMBotsi

final class StubTransport: BotsiTransport, @unchecked Sendable {
    struct Reply {
        let status: Int
        let body: String
    }

    struct Call {
        let path: String
        let method: String?
        let authorization: String?
        let body: [String: Any]
    }

    private let lock = NSLock()
    private let delay: Duration
    private var replies: [String: [Reply]] = [:]
    private var recorded: [Call] = []

    init(delay: Duration = .zero) {
        self.delay = delay
    }

    var calls: [Call] {
        lock.withLock { recorded }
    }

    func calls(to path: String) -> [Call] {
        calls.filter { $0.path == path }
    }

    /// Replies are used in order; the last one repeats.
    func stub(_ path: String, _ replies: Reply...) {
        lock.withLock { self.replies[path] = replies }
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let path = request.url?.path ?? ""
        let json = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        let call = Call(
            path: path,
            method: request.httpMethod,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            body: json ?? [:]
        )

        let reply: Reply? = lock.withLock {
            recorded.append(call)
            let queue = replies[path] ?? []

            if queue.count > 1 {
                replies[path] = Array(queue.dropFirst())
            }

            return queue.first
        }

        try await Task.sleep(for: delay)

        guard let reply, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil) else {
            throw URLError(.notConnectedToInternet)
        }

        return (Data(reply.body.utf8), response)
    }
}

final class InMemoryProfileStore: BotsiProfileStoring {
    private let lock = NSLock()
    private var stored: StoredBotsiProfile?

    init(_ stored: StoredBotsiProfile? = nil) {
        self.stored = stored
    }

    func load() -> StoredBotsiProfile? {
        lock.withLock { stored }
    }

    func save(_ profile: StoredBotsiProfile) {
        lock.withLock { stored = profile }
    }
}
