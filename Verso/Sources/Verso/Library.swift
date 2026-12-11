import Foundation
import Combine

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Card: Codable, Identifiable {
    var id: Int
    var georgian: String
    var english: String
    var learnt = false
}

struct Round: Codable {
    var queue: [Int]
    var flipped = false
}

struct Deck: Codable, Identifiable {
    var id = UUID()
    var name: String
    var cards: [Card]
    var stack = 0
    var rounds: [Int: Round] = [:]
    var learnt: Int { cards.filter(\.learnt).count }
    var stacks: Int { (cards.count + 24) / 25 }
    func indices(_ stack: Int) -> Range<Int> { stack * 25 ..< min(cards.count, (stack + 1) * 25) }
    var round: Round { rounds[stack] ?? Round(queue: indices(stack).filter { !cards[$0].learnt }) }
    var current: Card? { round.queue.first.map { cards[$0] } }
    var nextStack: Int? {
        (1..<stacks).map { (stack + $0) % stacks }.first { s in indices(s).contains { !cards[$0].learnt } }
    }
}

enum Rating: String { case learnt, again, good }

struct Chat: Codable {
    var page = "collections"
    var index = 0
    var target: UUID?
    var message: Int64?
    var leftovers: [Int64] = []
    var notice: String?
}

struct BotBook: Codable {
    var offset: Int64 = 0
    var chats: [String: Chat] = [:]
}

struct Library: Codable {
    var decks: [Deck] = []
    var selected: UUID?
    var revision = 0
    var bots: [String: BotBook] = [:]
    var active: Deck? { decks.first { $0.id == selected } }

    static func parse(_ bytes: Data) throws -> [Card] {
        guard bytes.count <= 10_000_000 else { throw Problem("Choose a text file smaller than 10 MB.") }
        guard var raw = String(data: bytes, encoding: .utf8) else { throw Problem("Save the file as UTF-8 plain text.") }
        if raw.first == "\u{FEFF}" { raw.removeFirst() }
        var result: [Card] = []
        var invalid: [Int] = []
        for (index, line) in raw.components(separatedBy: "\r\n").joined(separator: "\n")
            .components(separatedBy: .newlines).enumerated() {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let divider = line.range(of: " - ") ?? line.range(of: "-") else {
                invalid.append(index + 1); continue
            }
            let left = line[..<divider.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = line[divider.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !left.isEmpty, !right.isEmpty else { invalid.append(index + 1); continue }
            result.append(Card(id: result.count, georgian: left, english: right))
        }
        guard invalid.isEmpty else {
            throw Problem("Check line(s) \(invalid.prefix(8).map(String.init).joined(separator: ", ")). Each line needs Georgian - English. No cards were imported.")
        }
        guard !result.isEmpty else { throw Problem("The file contains no cards.") }
        return result
    }

    mutating func add(_ data: Data, name: String) throws {
        let title = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        var deck = Deck(name: title.isEmpty ? "Collection" : title, cards: try Self.parse(data))
        deck.rounds[0] = deck.round
        decks.append(deck)
        selected = deck.id
        revision += 1
    }

    mutating func choose(_ id: UUID, stack: Int? = nil, restart: Bool = false) {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { return }
        if let stack, (0..<decks[i].stacks).contains(stack) { decks[i].stack = stack }
        let s = decks[i].stack
        if restart { decks[i].rounds.removeValue(forKey: s) }
        let round = decks[i].round
        decks[i].rounds[s] = round
        selected = id
        revision += 1
    }

    mutating func study(_ rating: Rating?, at expected: Int) {
        guard expected == revision, let i = decks.firstIndex(where: { $0.id == selected }) else { return }
        var round = decks[i].round
        guard let id = round.queue.first else { return }
        if let rating {
            guard round.flipped else { return }
            round.queue.removeFirst()
            if rating == .again { round.queue.append(id) }
            if rating == .learnt { decks[i].cards[id].learnt = true }
            round.flipped = false
        } else {
            guard !round.flipped else { return }
            round.flipped = true
        }
        decks[i].rounds[decks[i].stack] = round
        revision += 1
    }

    mutating func mark(_ id: UUID, cards ids: Set<Int>, learnt: Bool) {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { return }
        for n in ids.sorted() where decks[i].cards.indices.contains(n) && decks[i].cards[n].learnt != learnt {
            decks[i].cards[n].learnt = learnt
            let stack = n / 25
            if var round = decks[i].rounds[stack] {
                if learnt {
                    if round.queue.first == n { round.flipped = false }
                    round.queue.removeAll { $0 == n }
                } else if !round.queue.contains(n) { round.queue.append(n) }
                decks[i].rounds[stack] = round
            }
        }
        revision += 1
    }
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var state = Library()
    @Published var error: String?
    private let file: URL
    private var readable = true
    init(directory: URL? = nil) {
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Verso")
        file = dir.appendingPathComponent("library.json")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                state = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
            }
        } catch {
            readable = false
            self.error = "Could not open your library at \(file.path). \(error.localizedDescription)"
        }
    }
    func save(_ change: (inout Library) throws -> Void) throws {
        guard readable else { throw Problem("The library could not be opened. Reopen Verso after restoring access.") }
        var updated = state
        try change(&updated)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        state = updated
    }
    func perform(_ change: (inout Library) throws -> Void) {
        do { try save(change) } catch { self.error = error.localizedDescription }
    }
}
