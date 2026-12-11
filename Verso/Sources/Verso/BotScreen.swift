import Foundation

struct BotButton: Equatable {
    var label: String
    var data: String
    init(_ label: String, _ data: String) { self.label = label; self.data = data }
}
struct Screen: Equatable {
    var text: String
    var rows: [[BotButton]] = []
}
enum BotScreens {
    static func short(_ value: String, _ limit: Int) -> String {
        guard value.utf16.count > limit else { return value }
        return String(decoding: value.utf16.prefix(limit - 1), as: UTF16.self) + "…"
    }
    static func pager(_ page: Int, count: Int, size: Int) -> [BotButton] {
        var row: [BotButton] = []
        if page > 0 { row.append(BotButton("‹ Previous", "page \(page - 1)")) }
        if (page + 1) * size < count { row.append(BotButton("Next ›", "page \(page + 1)")) }
        return row
    }
    static func make(_ state: Library, _ chat: Chat) -> Screen {
        var screen = content(state, chat)
        if let notice = chat.notice { screen.text = notice + "\n\n" + screen.text }
        return screen
    }
    private static func content(_ state: Library, _ chat: Chat) -> Screen {
        let rev = state.revision
        if chat.page == "import" {
            return Screen(text: "Send a UTF-8 .txt file as a document. Use one pair per line.\n\nფოტო - photo", rows: [[BotButton("Collections", "home")]])
        }
        if chat.page == "study", let deck = state.active {
            let heading = "\(short(deck.name, 120)) · Stack \(deck.stack + 1)/\(deck.stacks)"
            var screen: Screen
            if let card = deck.current {
                let flipped = deck.round.flipped
                let word = flipped ? short(card.georgian, 1600) + "\n\n" + short(card.english, 1600) : short(card.english, 3200)
                screen = Screen(text: "\(heading)\n\(deck.round.queue.count) left this session\n\n\(word)", rows: [
                    flipped ? ["learnt", "again", "good"].map { BotButton($0.capitalized, "\($0) \(rev)") } : [BotButton("Flip", "flip \(rev)")]
                ])
            } else {
                screen = Screen(text: "\(heading)\n\nStack complete\n\(deck.learnt) learnt · \(deck.cards.count - deck.learnt) to learn")
                if let next = deck.nextStack { screen.rows.append([BotButton("Study stack \(next + 1)", "stack \(next) \(rev)")]) }
                if deck.indices(deck.stack).contains(where: { !deck.cards[$0].learnt }) {
                    screen.rows.append([BotButton("Start new session", "restart \(rev)")])
                }
            }
            screen.rows.append([BotButton("Stacks", "stacks \(rev)"), BotButton("Edit cards", "edit \(rev)"), BotButton("Collections", "home")])
            return screen
        }
        if let d = state.decks.first(where: { $0.id == chat.target }), ["edit","stacks"].contains(chat.page) {
            let editing = chat.page == "edit"
            let total = editing ? d.cards.count : d.stacks
            let page = min(chat.index, (total - 1) / 8)
            var screen = Screen(text: "\(short(d.name, 120))\n" + (editing ? "Edit cards · Tap a card to change its status.\n✓ Learnt     ○ To learn" : "Choose a stack"))
            for n in (page * 8)..<min(total, (page + 1) * 8) {
                if editing {
                    let c = d.cards[n]
                    screen.rows.append([BotButton("\(c.learnt ? "✓" : "○") \(short(c.english, 27)) · \(short(c.georgian, 27))", "mark \(n) \(rev)")])
                } else {
                    let learnt = d.indices(n).filter { d.cards[$0].learnt }.count
                    screen.rows.append([BotButton("Stack \(n + 1) · \(learnt)/\(d.indices(n).count) learnt", "stack \(n) \(rev)")])
                }
            }
            let nav = pager(page, count: total, size: 8)
            if !nav.isEmpty { screen.rows.append(nav) }
            screen.rows.append([BotButton("Study", "resume"), BotButton("Collections", "home")])
            return screen
        }
        var screen = Screen(text: state.decks.isEmpty ? "Collections\n\nImport a word list to start studying." : "Collections")
        let page = min(chat.index, max(0, (state.decks.count - 1) / 8))
        for n in page * 8..<min(state.decks.count, (page + 1) * 8) {
            let d = state.decks[n]
            screen.rows.append([BotButton("\(short(d.name, 28)) · \(d.learnt) learnt · \(d.cards.count - d.learnt) to learn", "open \(n)")])
        }
        let nav = pager(page, count: state.decks.count, size: 8)
        if !nav.isEmpty { screen.rows.append(nav) }
        screen.rows.append([BotButton("Import file", "import")])
        return screen
    }

    static func tap(_ data: String, state: inout Library, chat: inout Chat) {
        let parts = data.split(separator: " ").map(String.init)
        guard let action = parts.first else { return }
        chat.notice = nil
        let n = parts.count > 1 ? Int(parts[1]) : nil
        let guarded = ["flip","learnt","again","good","mark","stack","restart","stacks","edit"]
        if guarded.contains(action), parts.last.flatMap(Int.init) != state.revision { return }
        switch action {
        case "home": chat.page = "collections"; chat.index = 0
        case "import": chat.page = "import"
        case "resume": chat.page = "study"
        case "open":
            if let n, state.decks.indices.contains(n) { state.choose(state.decks[n].id); chat.page = "study" }
        case "flip", "learnt", "again", "good": state.study(Rating(rawValue: action), at: state.revision)
        case "restart": if let id = state.selected { state.choose(id, restart: true) }
        case "edit","stacks": chat.target = state.selected; chat.page = action; chat.index = 0
        case "page": if let n, n >= 0 { chat.index = min(n, 1_000_000) }
        case "mark":
            if let n, let d = state.decks.first(where: { $0.id == chat.target }), d.cards.indices.contains(n) {
                state.mark(d.id, cards: [n], learnt: !d.cards[n].learnt)
            }
        case "stack":
            if let n, let id = chat.page == "stacks" ? chat.target : state.selected {
                state.choose(id, stack: n); chat.page = "study"
            }
        default: break
        }
    }
}
