import XCTest
@testable import Verso

final class StudyTests: XCTestCase {
    func testImportAndStacks() throws {
        var db = Library()
        let lines = ["\u{FEFF}ფოტო - photo", "მზე-sun", "ა-ბ - x-ray - another meaning"] + (4...1000).map { "სიტყვა\($0) - word \($0)" }
        try db.add(Data(lines.joined(separator: "\r\n\r\n").utf8), name: "Vocabulary.txt")
        let d = try XCTUnwrap(db.active)
        XCTAssertEqual(d.stacks, 40)
        XCTAssertEqual(d.name, "Vocabulary")
        XCTAssertEqual(d.cards[0].english, "photo")
        XCTAssertEqual(d.cards[0].georgian, "ფოტო")
        XCTAssertEqual(d.cards[1].english, "sun")
        XCTAssertEqual(d.cards[2].georgian, "ა-ბ")
        XCTAssertEqual(d.cards[2].english, "x-ray - another meaning")
        db.choose(d.id, stack: 39)
        XCTAssertEqual(db.active?.round.queue, Array(975..<1000))
        try db.add(Data((1...26).map { "ა - \($0)" }.joined(separator: "\n").utf8), name: "short.txt")
        db.choose(try XCTUnwrap(db.selected), stack: 1)
        XCTAssertEqual(db.active?.round.queue, [25])
        for bad in ["", "ა", " - word", "ა - ", "ა - a\nwrong"] {
            XCTAssertThrowsError(try db.add(Data(bad.utf8), name: "Invalid"))
        }
        XCTAssertEqual(db.decks.count, 2)
    }

    func testCrossInterfaceSessionAndEditor() throws {
        var db = Library()
        try db.add(Data("ა - first\nბ - second\nგ - third".utf8), name: "test")
        var chat = Chat(page: "study")
        func botTap(_ label: String) throws {
            let screen = BotScreens.make(db, chat)
            let data = try XCTUnwrap(screen.rows.flatMap { $0 }.first { $0.label == label }?.data)
            BotScreens.tap(data, state: &db, chat: &chat)
        }
        XCTAssertFalse(BotScreens.make(db, chat).text.contains("ა"))
        db.study(nil, at: db.revision)
        XCTAssertTrue(BotScreens.make(db, chat).text.contains("ა"))
        let old = "again \(db.revision)"
        try botTap("Again")
        BotScreens.tap(old, state: &db, chat: &chat)
        XCTAssertEqual(db.active?.round.queue, [1, 2, 0])
        try botTap("Flip"); try botTap("Good")
        try botTap("Flip"); try botTap("Learnt")
        XCTAssertEqual(db.active?.round.queue, [0])
        try botTap("Flip"); try botTap("Good")
        XCTAssertNil(db.active?.current)
        try botTap("Start new session")
        XCTAssertEqual(db.active?.round.queue, [0, 1])
        try botTap("Edit cards")
        try botTap("✓ third · გ")
        XCTAssertEqual(db.active?.round.queue, [0, 1, 2])
        db.study(nil, at: db.revision)
        db.mark(try XCTUnwrap(db.selected), cards: [0, 2], learnt: true)
        XCTAssertEqual(db.active?.round.queue, [1])
        XCTAssertEqual(db.active?.round.flipped, false)
        XCTAssertEqual(db.active?.learnt, 2)
    }

    @MainActor func testPersistedSession() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(directory: dir)
        try store.save { s in try s.add(Data("კი - yes".utf8), name: "words.txt"); s.study(nil, at: s.revision) }
        let reloaded = Store(directory: dir)
        XCTAssertEqual(reloaded.state.active?.round.flipped, true)
        XCTAssertEqual(reloaded.state.active?.current?.georgian, "კი")
    }
}
