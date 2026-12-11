import SwiftUI
import UniformTypeIdentifiers
import AppKit

@main
struct VersoApp: App {
    @StateObject private var store: Store
    @StateObject private var bot: Bot
    init() {
        let directory = ProcessInfo.processInfo.environment["VERSO_TEST_DIRECTORY"].map { URL(fileURLWithPath: $0) }
        let model = Store(directory: directory)
        _store = StateObject(wrappedValue: model)
        _bot = StateObject(wrappedValue: Bot(model, restore: directory == nil))
    }
    var body: some Scene {
        Window("Verso", id: "main") {
            RootView(store: store, bot: bot)
                .frame(minWidth: 810, minHeight: 560)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 710)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Import Collection…") { NotificationCenter.default.post(name: .importCollection, object: nil) }
                    .keyboardShortcut("o")
            }
        }
    }
}
extension Notification.Name { static let importCollection = Self("verso.import") }

enum Ink {
    static let paper = Color(red: 0.982, green: 0.977, blue: 0.958)
    static let side = Color(red: 0.942, green: 0.938, blue: 0.912)
    static let dark = Color(red: 0.105, green: 0.122, blue: 0.114)
    static let moss = Color(red: 0.135, green: 0.272, blue: 0.211)
    static let pale = Color(red: 0.82, green: 0.89, blue: 0.67)
    static let quiet = Color(red: 0.34, green: 0.37, blue: 0.33)
}
struct Micro: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.45) }
}
struct TileButton: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 17).frame(minHeight: 38)
            .background(primary ? Ink.moss : Color.white.opacity(0.68), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(primary ? .clear : Ink.dark.opacity(0.13)))
            .foregroundStyle(primary ? Color.white : Ink.dark)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
struct DeckGlyph: View {
    var large = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 1.6).rotationEffect(.degrees(-21)).offset(x: -3, y: -1)
            RoundedRectangle(cornerRadius: 3).fill(large ? Ink.moss : Ink.side)
            RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 1.6)
            Capsule().frame(width: large ? 10 : 6, height: 1.5)
        }.frame(width: large ? 19 : 13, height: large ? 24 : 17)
    }
}

struct RootView: View {
    @ObservedObject var store: Store
    @ObservedObject var bot: Bot
    @State private var importing = false
    @State private var settings = false
    @State private var editing: UUID?
    @State private var search = ""
    private var decks: [Deck] {
        store.state.decks.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    DeckGlyph(large: true).foregroundStyle(Ink.pale).frame(width: 38, height: 38).background(Ink.moss, in: RoundedRectangle(cornerRadius: 10))
                    Text("Verso").font(.system(size: 31, weight: .semibold, design: .serif))
                }.padding(.top, 40).padding(.bottom, 35).padding(.horizontal, 20)
                HStack { Micro("Collections"); Spacer(); Text("\(store.state.decks.count)").monospacedDigit() }
                    .font(.caption).foregroundStyle(Ink.quiet).padding(.horizontal, 21)
                if store.state.decks.count > 5 {
                    TextField("Find collection", text: $search).textFieldStyle(.roundedBorder).padding(.horizontal, 14).padding(.top, 10)
                }
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(decks) { d in
                            Button {
                                store.perform { $0.choose(d.id) }
                            } label: {
                                HStack(spacing: 11) {
                                    DeckGlyph().foregroundStyle(Ink.moss)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(d.name).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                                        Text("\(d.learnt) learnt · \(d.cards.count - d.learnt) to learn").font(.system(size: 11)).foregroundStyle(Ink.quiet)
                                    }
                                    Spacer(minLength: 0)
                                }.padding(.horizontal, 12).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(d.id == store.state.selected ? Color.white.opacity(0.93) : .clear, in: RoundedRectangle(cornerRadius: 9))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).help(d.name)
                        }
                        if decks.isEmpty { Text(search.isEmpty ? "No collections yet" : "No matches").font(.callout).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
                    }.padding(10)
                }
                Button { importing = true } label: { Label("Import file", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(TileButton()).padding(.horizontal, 15).padding(.bottom, 14)
                Divider()
                Button { settings = true } label: {
                    HStack { Image(systemName: "paperplane"); Text("Telegram"); Spacer(); Circle().fill(bot.status.hasPrefix("Connected") ? Ink.moss : .gray.opacity(0.55)).frame(width: 7, height: 7) }
                    .padding(.horizontal, 21).frame(height: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).help(bot.status)
            }.frame(width: 224).background(Ink.side)
            VStack(alignment: .leading, spacing: 0) {
                if let d = store.state.active {
                    StudyView(store: store, deck: d, editing: { editing = d.id })
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Micro("Study desk").foregroundStyle(Ink.quiet)
                        Spacer()
                        ZStack {
                            RoundedRectangle(cornerRadius: 20).fill(Ink.pale).rotationEffect(.degrees(-7)).offset(x: -7, y: -4)
                            RoundedRectangle(cornerRadius: 20).fill(Ink.moss)
                            VStack(alignment: .leading) {
                                Micro("English   /   Georgian").foregroundStyle(Ink.pale)
                                Spacer()
                                Text("photo").font(.system(size: 51, design: .serif)).foregroundStyle(.white)
                                Text("ფოტო").font(.system(size: 21)).foregroundStyle(Ink.pale)
                            }.padding(23).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }.frame(width: 242, height: 151).padding(.bottom, 34).accessibilityLabel("Example card. photo, ფოტო")
                        Text("Your first collection").font(.system(size: 38, weight: .medium, design: .serif))
                        Text("Import a Georgian–English word list to study in stacks of 25.").foregroundStyle(Ink.quiet).padding(.top, 9)
                        Button { importing = true } label: { Label("Import word list", systemImage: "square.and.arrow.down") }
                            .buttonStyle(TileButton(primary: true)).padding(.top, 23)
                        Spacer()
                        Text("Plain text (.txt)   ·   One Georgian - English pair per line").font(.caption).foregroundStyle(Ink.quiet)
                    }.padding(38)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(Ink.paper)
        }.foregroundStyle(Ink.dark).tint(Ink.moss)
        .onReceive(NotificationCenter.default.publisher(for: .importCollection)) { _ in importing = true }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                store.perform { try $0.add(Data(contentsOf: url), name: url.lastPathComponent) }
            case .failure(let error): if (error as NSError).code != NSUserCancelledError { store.error = error.localizedDescription }
            }
        }
        .sheet(isPresented: $settings) { SettingsView(bot: bot) }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let id = editing { Editor(store: store, id: id) }
        }
        .alert("Verso", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
}

struct StudyView: View {
    @ObservedObject var store: Store
    let deck: Deck
    let editing: () -> Void
    var body: some View {
        let rev = store.state.revision
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Micro("Study desk").foregroundStyle(Ink.quiet)
                Spacer()
                Button(action: editing) { Label("Edit cards", systemImage: "slider.horizontal.3") }.buttonStyle(TileButton())
            }
            Spacer(minLength: 12)
            Text(deck.name).font(.system(size: 33, weight: .medium, design: .serif)).lineLimit(2).truncationMode(.middle).help(deck.name)
            HStack(spacing: 12) {
                Menu {
                    ForEach(0..<deck.stacks, id: \.self) { i in
                        let range = deck.indices(i)
                        let learnt = range.filter { deck.cards[$0].learnt }.count
                        Button("Stack \(i + 1) · \(learnt) learnt · \(range.count - learnt) to learn") {
                            store.perform { $0.choose(deck.id, stack: i) }
                        }
                    }
                } label: { Text("Stack \(deck.stack + 1) of \(deck.stacks)") }.fixedSize()
                Text("\(deck.round.queue.count) left this session").font(.callout).foregroundStyle(Ink.quiet)
            }.padding(.top, 10).padding(.bottom, 22)
            ZStack {
                RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.79, green: 0.82, blue: 0.72)).padding(.horizontal, 9).offset(y: 7)
                RoundedRectangle(cornerRadius: 20).fill(deck.round.flipped ? Color(red: 0.85, green: 0.90, blue: 0.76) : Ink.moss)
                let front = !deck.round.flipped
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Micro(deck.current == nil ? "Session" : (front ? "English" : "Georgian"))
                        Spacer()
                        Image(systemName: front ? "rectangle.portrait" : "rectangle.on.rectangle.angled")
                    }.foregroundStyle(front ? Ink.pale : Ink.moss)
                    Spacer(minLength: 0)
                    if let card = deck.current {
                        ScrollView {
                            VStack(spacing: 9) {
                                Text(front ? card.english : card.georgian).font(.system(size: 50, weight: .regular, design: .serif)).fixedSize(horizontal: false, vertical: true)
                                if !front { Text(card.english).font(.system(size: 18)).foregroundStyle(Ink.moss) }
                            }.frame(maxWidth: .infinity)
                        }.scrollIndicators(.automatic).frame(maxHeight: 124).multilineTextAlignment(.center)
                    } else {
                        Text("Stack complete").font(.system(size: 41, design: .serif)).frame(maxWidth: .infinity)
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Micro(deck.current == nil ? "Finished" : (front ? "Front" : "Back"))
                        Spacer()
                        if let c = deck.current { Text(String(format: "%02d / %02d", c.id % 25 + 1, deck.indices(deck.stack).count)).font(.system(size: 11, design: .monospaced)) }
                    }.foregroundStyle(front ? Ink.pale : Ink.moss)
                }.padding(23).foregroundStyle(front ? Color.white : Ink.dark)
            }.frame(minHeight: 176, maxHeight: 320).padding(.bottom, 24)
            HStack {
                Spacer()
                if deck.current != nil {
                    if deck.round.flipped {
                        ForEach([Rating.learnt, .again, .good], id: \.rawValue) { rating in
                            Button { store.perform { $0.study(rating, at: rev) } } label: {
                                Label(rating.rawValue.capitalized, systemImage: rating == .learnt ? "checkmark.circle" : rating == .again ? "arrow.counterclockwise" : "checkmark")
                            }.buttonStyle(TileButton(primary: rating == .good))
                            .help(rating == .learnt ? "Remove from future sessions" : rating == .again ? "Return to the end of this session" : "Set aside until a new session")
                        }
                    } else {
                        Button { store.perform { $0.study(nil, at: rev) } } label: { Label("Flip", systemImage: "arrow.triangle.2.circlepath").frame(minWidth: 82) }
                            .buttonStyle(TileButton(primary: true)).keyboardShortcut(.space, modifiers: [])
                    }
                } else {
                    if let n = deck.nextStack { Button("Study stack \(n + 1)") { store.perform { $0.choose(deck.id, stack: n) } }.buttonStyle(TileButton(primary: true)) }
                    if deck.indices(deck.stack).contains(where: { !deck.cards[$0].learnt }) {
                        Button("Start new session") { store.perform { $0.choose(deck.id, restart: true) } }.buttonStyle(TileButton())
                    } else if deck.nextStack == nil {
                        Label("All cards learnt", systemImage: "checkmark.circle").foregroundStyle(Ink.moss)
                    }
                }
                Spacer()
            }
            Spacer(minLength: 16)
            HStack { Micro("Collection progress"); Spacer(); Text("\(deck.learnt) of \(deck.cards.count) learnt").font(.caption).monospacedDigit() }.foregroundStyle(Ink.quiet)
            GeometryReader { g in
                Capsule().fill(Ink.moss.opacity(0.11)).overlay(alignment: .leading) {
                    Capsule().fill(Ink.moss).frame(width: g.size.width * CGFloat(deck.learnt) / CGFloat(deck.cards.count))
                }
            }.frame(height: 4).padding(.top, 9)
        }.padding(.horizontal, 34).padding(.top, 31).padding(.bottom, 25)
    }
}
