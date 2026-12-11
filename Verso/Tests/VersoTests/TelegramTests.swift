import XCTest
@testable import Verso

private final class MockTelegram: URLProtocol {
    static let lock = NSLock()
    static var updates: [Object] = []
    static var requests: [(String, Object)] = []
    static func synced<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let method = request.url!.lastPathComponent
        var payload = request.httpBody
        if payload == nil, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
            payload = data
        }
        let body = payload.flatMap { try? JSONSerialization.jsonObject(with: $0) as? Object } ?? [:]
        let result: Any = Self.synced {
            Self.requests.append((method, body))
            switch method {
            case "getMe": return ["username": "unit_test_bot"]
            case "sendMessage": return ["message_id": (Int64(body["chat_id"] as? String ?? "0") ?? 0) + 10]
            case "getFile": return ["file_path": "documents/deck.txt"]
            case "getUpdates":
                let queued = Self.updates
                Self.updates = []
                return queued
            default: return true
            }
        }
        let bytes = method == "deck.txt" ? Data("ფოტო - photo\nმზე - sun".utf8) : try! JSONSerialization.data(withJSONObject: ["ok": true, "result": result])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class TelegramTests: XCTestCase {
    @MainActor func testPrivateChatsStayInSyncAndCleanUp() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(directory: dir)
        let bot = Bot(store, restore: false)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockTelegram.self]
        let session = URLSession(configuration: config)
        let api = TelegramAPI(token: "1:test", session: session)
        let room: Object = ["id": 100, "type": "private"]
        let msg: Object = ["message_id": 1, "chat": room, "document": ["file_id": "xyz", "file_name": "Words.txt"]]
        MockTelegram.synced { MockTelegram.requests = []; MockTelegram.updates = [["update_id": 1, "message": msg]] }
        let task = Task { await bot.run(api) }
        defer { task.cancel(); session.invalidateAndCancel() }
        func until(line: UInt = #line, _ done: () -> Bool) async throws {
            for _ in 0..<300 {
                if done() { return }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            throw Problem("Timed out waiting for a simulated Telegram update at test line \(line). \(bot.status)")
        }
        func called(_ method: String, text: String = "") -> Bool {
            MockTelegram.synced {
                MockTelegram.requests.contains { $0.0 == method && (text.isEmpty || ($0.1["text"] as? String ?? "").contains(text)) }
            }
        }
        try await until { called("deleteMessage") && store.state.bots["1"]?.chats["100"]?.message == 110 }
        XCTAssertEqual(store.state.active?.current?.english, "photo")
        XCTAssertTrue(called("sendMessage", text: "photo"))
        try store.save { $0.study(nil, at: $0.revision) }
        try await until { called("editMessageText", text: "ფოტო") }
        let callback: Object = ["id": "abc", "message": ["message_id": 110, "chat": room], "data": "learnt \(store.state.revision)"]
        MockTelegram.synced { MockTelegram.updates.append(["update_id": 2, "callback_query": callback]) }
        try await until { store.state.active?.learnt == 1 && called("editMessageText", text: "sun") }
        XCTAssertEqual(store.state.active?.round.queue, [1])
        let msg2: Object = ["message_id": 1, "chat": ["id": 200, "type": "private"], "text": "/start"]
        MockTelegram.synced { MockTelegram.updates.append(["update_id": 3, "message": msg2]) }
        try await until { store.state.bots["1"]?.chats["200"]?.message == 210 }
        let cb2: Object = ["id": "def", "message": ["message_id": 210, "chat": ["id": 200, "type": "private"]], "data": "open 0"]
        MockTelegram.synced { MockTelegram.updates.append(["update_id": 4, "callback_query": cb2]) }
        try await until { store.state.bots["1"]?.offset == 5 }
        XCTAssertEqual(store.state.active?.learnt, 1)
        XCTAssertEqual(store.state.active?.current?.english, "sun")
        XCTAssertEqual(MockTelegram.synced { MockTelegram.requests.filter { $0.0 == "sendMessage" }.count }, 2)
    }
}
