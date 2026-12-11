import SwiftUI

struct Editor: View {
    @ObservedObject var store: Store
    let id: UUID
    @Environment(\.dismiss) var dismiss
    @State private var search = ""
    @State private var selection: Set<Int> = []
    @State private var filter = 0
    var body: some View {
        if let deck = store.state.decks.first(where: { $0.id == id }) {
            let visible = deck.cards.filter { c in
                (filter == 0 || c.learnt == (filter == 2)) &&
                (search.isEmpty || c.english.localizedCaseInsensitiveContains(search) || c.georgian.localizedCaseInsensitiveContains(search))
            }
            VStack(alignment: .leading, spacing: 15) {
                HStack { Micro("Collection editor"); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
                Text(deck.name).font(.system(size: 26, design: .serif)).lineLimit(1)
                HStack {
                    TextField("Find a word", text: $search).textFieldStyle(.roundedBorder)
                    Picker("Status", selection: $filter) {
                        Text("All").tag(0); Text("To learn").tag(1); Text("Learnt").tag(2)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 218)
                }
                List(visible) { c in
                    HStack(spacing: 12) {
                        Toggle("", isOn: Binding(get: { selection.contains(c.id) }, set: { yes in
                            if yes { selection.insert(c.id) } else { selection.remove(c.id) }
                        })).labelsHidden().toggleStyle(.checkbox).accessibilityLabel("Select \(c.english)")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.english).fontWeight(.medium)
                            Text(c.georgian).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(c.learnt ? "Learnt" : "To learn").font(.caption).foregroundStyle(Ink.quiet)
                    }.padding(.vertical, 3)
                }.listStyle(.inset)
                HStack {
                    Text("\(selection.count) selected").foregroundStyle(Ink.quiet)
                    Spacer()
                    Button("Mark to learn") { store.perform { $0.mark(id, cards: selection, learnt: false) }; selection.removeAll() }.disabled(selection.isEmpty)
                    Button("Mark learnt") { store.perform { $0.mark(id, cards: selection, learnt: true) }; selection.removeAll() }.disabled(selection.isEmpty)
                }
            }.padding(23).frame(width: 585, height: 510).background(Ink.paper)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var bot: Bot
    @Environment(\.dismiss) var dismiss
    @State private var token = ""
    @State private var issue: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack { Micro("Connection"); Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
            Text("Telegram").font(.system(size: 32, design: .serif))
            Text("Create a bot with /newbot in @BotFather, then paste its token here.").fixedSize(horizontal: false, vertical: true)
            SecureField("Bot token", text: $token).textFieldStyle(.roundedBorder)
            HStack {
                Button(bot.enabled ? "Update token" : "Connect") {
                    do { try bot.connect(token); token = ""; issue = nil } catch { issue = error.localizedDescription }
                }.buttonStyle(TileButton(primary: true)).disabled(token.isEmpty)
                if bot.enabled {
                    Button("Disconnect") {
                        do { try bot.disconnect(); issue = nil } catch { issue = error.localizedDescription }
                    }.buttonStyle(TileButton())
                }
            }
            Text(issue ?? bot.status).font(.callout).foregroundStyle(Ink.moss).textSelection(.enabled)
            Divider()
            Text("Keep Verso running and your Mac awake to use the bot. Send /start in a private chat. Everyone who opens the bot shares your collections and progress.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
        }.padding(26).frame(width: 450).background(Ink.paper)
    }
}
