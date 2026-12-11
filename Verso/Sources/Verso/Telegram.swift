import Foundation
import Security

enum TokenVault {
    static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "studio.verso.flashcards", kSecAttrAccount as String: "telegram"] }
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func write(_ token: String?) throws {
        guard let token else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem("Could not remove the token from Keychain.") }
            return
        }
        let value = [kSecValueData as String: Data(token.utf8)]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Problem("Could not save the token in Keychain.") }
    }
}

typealias Object = [String: Any]
struct APIError: Error {
    var code: Int
    var detail: String
    var retry: Int
}
struct TelegramAPI {
    let token: String
    var session = URLSession.shared
    func fetch(_ url: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: url)
            guard let http = response as? HTTPURLResponse else { throw Problem("No response from Telegram.") }
            return (data, http)
        } catch is URLError { throw Problem("Telegram is unreachable. Check your connection.") }
    }
    func call(_ method: String, _ body: Object = [:]) async throws -> Any {
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/\(method)") else { throw Problem("Invalid bot token.") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, http) = try await fetch(req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? Object
        guard obj?["ok"] as? Bool == true, let result = obj?["result"] else {
            throw APIError(code: obj?["error_code"] as? Int ?? http.statusCode, detail: obj?["description"] as? String ?? "Request failed", retry: (obj?["parameters"] as? Object)?["retry_after"] as? Int ?? 3)
        }
        return result
    }
    func download(_ doc: Object) async throws -> (Data, String) {
        guard let name = doc["file_name"] as? String, name.lowercased().hasSuffix(".txt"),
              let id = doc["file_id"] as? String else { throw Problem("Send a .txt file as a document.") }
        guard doc["file_size"] as? Int ?? 0 <= 10_000_000 else { throw Problem("Choose a file smaller than 10 MB.") }
        guard let file = try await call("getFile", ["file_id": id]) as? Object, let path = file["file_path"] as? String,
              let url = URL(string: "https://api.telegram.org/file/bot\(token)/\(path)") else { throw Problem("Telegram could not open this file.") }
        let (data, reply) = try await fetch(URLRequest(url: url, timeoutInterval: 30))
        guard reply.statusCode == 200 else { throw Problem("File download failed. Send it again.") }
        return (data, name)
    }
}

@MainActor
final class Bot: ObservableObject {
    @Published var status = "Disconnected"
    @Published var enabled = false
    private var task: Task<Void, Never>?
    private let store: Store
    init(_ store: Store, restore: Bool = true) {
        self.store = store
        if restore, let token = TokenVault.read() { launch(token) }
    }
    func connect(_ input: String) throws {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.range(of: #"^[0-9]+:[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { throw Problem("Paste the full token from BotFather.") }
        try TokenVault.write(token)
        launch(token)
    }
    func disconnect() throws {
        try TokenVault.write(nil)
        task?.cancel(); enabled = false; status = "Disconnected"
    }
    private func launch(_ token: String) {
        task?.cancel()
        enabled = true; status = "Connecting…"
        task = Task { await run(TelegramAPI(token: token)) }
    }
    func run(_ api: TelegramAPI) async {
        var name: String?
        let key = String(api.token.prefix { $0 != ":" })
        var painted: [String: Screen] = [:]
        while !Task.isCancelled {
            do {
                if name == nil {
                    let me = try await api.call("getMe") as? Object
                    try Task.checkCancellation()
                    name = me?["username"] as? String ?? "Telegram"
                }
                for id in (store.state.bots[key]?.chats.keys.sorted() ?? []) {
                    try await render(api, key, id, cache: &painted)
                }
                try Task.checkCancellation()
                let offset = store.state.bots[key]?.offset ?? 0
                let updates = try await api.call("getUpdates", ["offset": offset, "timeout": 2, "limit": 30, "allowed_updates": ["message", "callback_query"]]) as? [Object] ?? []
                for update in updates {
                    try Task.checkCancellation()
                    try await handle(api, key, update)
                    if let message = update["message"] as? Object,
                       let room = message["chat"] as? Object, let id = room["id"] as? Int64 {
                        // A new command also recovers a screen the user deleted manually.
                        painted.removeValue(forKey: String(id))
                    }
                }
                try Task.checkCancellation()
                let label = "Connected · @\(name ?? "")"
                if status != label { status = label }
            } catch {
                if Task.isCancelled { return }
                let apiError = error as? APIError
                status = apiError.map { "Telegram · \($0.detail)" } ?? error.localizedDescription
                if apiError?.code == 401 { return }
                try? await Task.sleep(nanoseconds: UInt64(max(1, apiError?.retry ?? 3)) * 1_000_000_000)
            }
        }
    }

    private func handle(_ api: TelegramAPI, _ key: String, _ update: Object) async throws {
        guard let uid = update["update_id"] as? Int64 else { return }
        let cb = update["callback_query"] as? Object
        let msg = (update["message"] ?? cb?["message"]) as? Object
        let room = msg?["chat"] as? Object
        let chatID = room?["id"] as? Int64
        if let cid = cb?["id"] { _ = try? await api.call("answerCallbackQuery", ["callback_query_id": cid]) }
        var upload: (Data, String)?
        var notice: String?
        if room?["type"] as? String == "private", let doc = msg?["document"] as? Object, cb == nil {
            do { upload = try await api.download(doc) } catch let issue as Problem { notice = issue.message }
              catch let issue as APIError where issue.code == 400 { notice = "Could not open the document. Please send it again." }
        }
        try Task.checkCancellation()
        try store.save { state in
            var book = state.bots[key] ?? BotBook()
            guard uid >= book.offset else { return }
            book.offset = uid + 1
            if let chatID, room?["type"] as? String == "private" {
                let id = String(chatID)
                var chat = book.chats[id] ?? Chat()
                if let cb {
                    if let mid = msg?["message_id"] as? Int64 {
                        if mid == chat.message, let data = cb["data"] as? String { BotScreens.tap(data, state: &state, chat: &chat) }
                        else if mid != chat.message && !chat.leftovers.contains(mid) { chat.leftovers.append(mid) }
                    }
                } else {
                    if let mid = msg?["message_id"] as? Int64 { chat.leftovers.append(mid) }
                    chat.notice = notice
                    if let (bytes, filename) = upload {
                        do { try state.add(bytes, name: filename); chat.page = "study" }
                        catch { chat.notice = error.localizedDescription }
                    } else if notice == nil { chat.page = "collections"; chat.index = 0 }
                }
                book.chats[id] = chat
            }
            state.bots[key] = book
        }
    }

    private func render(_ api: TelegramAPI, _ key: String, _ id: String, cache: inout [String: Screen]) async throws {
        guard let chat = store.state.bots[key]?.chats[id] else { return }
        let screen = BotScreens.make(store.state, chat)
        do {
            if cache[id] != screen || chat.message == nil {
                var body: Object = ["chat_id": id, "text": screen.text, "reply_markup": ["inline_keyboard": screen.rows.map { $0.map { ["text": $0.label, "callback_data": $0.data] } }]]
                var needsNew = chat.message == nil
                if let mid = chat.message {
                    body["message_id"] = mid
                    do { _ = try await api.call("editMessageText", body) }
                    catch let e as APIError where e.code == 400 && e.detail.contains("not modified") {}
                    catch let e as APIError where e.code == 400 && (e.detail.contains("not found") || e.detail.contains("can't be edited")) { needsNew = true }
                }
                try Task.checkCancellation()
                if needsNew {
                    body.removeValue(forKey: "message_id")
                    let sent = try await api.call("sendMessage", body) as? Object
                    guard let mid = sent?["message_id"] as? Int64 else { throw Problem("Missing message identifier.") }
                    try store.save {
                        if let old = chat.message { $0.bots[key]?.chats[id]?.leftovers.append(old) }
                        $0.bots[key]?.chats[id]?.message = mid
                    }
                }
                cache[id] = screen
            }
            for mid in store.state.bots[key]?.chats[id]?.leftovers ?? [] {
                try Task.checkCancellation()
                do { _ = try await api.call("deleteMessage", ["chat_id": id, "message_id": mid]) }
                catch let e as APIError where e.code == 400 {}
                try store.save { $0.bots[key]?.chats[id]?.leftovers.removeAll { $0 == mid } }
            }
        } catch let e as APIError where e.code == 403 || (e.code == 400 && e.detail.contains("chat not found")) {
            try store.save { $0.bots[key]?.chats.removeValue(forKey: id) }
            cache.removeValue(forKey: id)
        }
    }
}
