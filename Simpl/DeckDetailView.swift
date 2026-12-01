import SwiftUI
import SwiftData

// MARK: - Notebook screen
struct DeckDetailView: View {
    @Bindable var deck: Deck
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var modelContext

    @State private var tab = 0
    @State private var search = ""
    @State private var openNote: NoteDocument?
    @State private var editingCard: Flashcard?
    @State private var addingCard = false
    @State private var importing = false
    @State private var session: StudySession?
    @State private var filter: CardFilter = .all
    @Query private var logs: [ReviewLog]
    @AppStorage("newPerDay") private var newPerDay = 20

    private enum CardFilter: String, CaseIterable, Identifiable {
        case all = "All cards", due = "Due", new = "New", learning = "Learning", mastered = "Mastered", starred = "Starred", trouble = "Trouble spots"
        var id: String { rawValue }
        func matches(_ c: Flashcard) -> Bool {
            switch self {
            case .all: return true
            case .due: return c.isDue && c.state != 0
            case .new: return c.mastery == .new
            case .learning: return c.mastery == .learning
            case .mastered: return c.mastery == .mastered
            case .starred: return c.isStarred
            case .trouble: return c.lapses > 0
            }
        }
    }

    /// Today's study queue for this notebook, respecting the daily new-card limit.
    private var queue: [Flashcard] { StudyQueue.build(deck.allCards, logs: logs, newLimit: newPerDay) }

    private var showsNotes: Bool { deck.workspaceType != "Flashcards" }
    private var showsCards: Bool { deck.workspaceType != "Notes" }
    private var section: Int { !showsCards ? 0 : !showsNotes ? 1 : tab }

    private var notes: [NoteDocument] {
        (deck.notes ?? []).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search) }
            .sorted { $0.modifiedAt > $1.modifiedAt }
    }
    private var cards: [Flashcard] {
        deck.allCards.filter { filter.matches($0) }
            .filter { search.isEmpty || $0.front.localizedCaseInsensitiveContains(search) || $0.back.localizedCaseInsensitiveContains(search) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsNotes && showsCards {
                Picker("Section", selection: $tab) {
                    Text("Documents (\(deck.notes?.count ?? 0))").tag(0)
                    Text("Flashcards (\(deck.cards?.count ?? 0))").tag(1)
                }
                .pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
            }
            List {
                if section == 0 { noteRows } else { cardRows }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay { emptyState }
            .animation(.snappy, value: tab)
            .animation(.snappy, value: deck.cards?.count ?? 0)
            .animation(.snappy, value: deck.notes?.count ?? 0)
        }
        .background(scheme.canvas)
        .searchable(text: $search, prompt: section == 0 ? "Search documents" : "Search flashcards")
        .navigationTitle(deck.title)
        .toolbar { toolbarContent }
        .navigationDestination(item: $openNote) { NoteEditorView(note: $0) }
        .sheet(item: $editingCard) { CardEditorView(deck: deck, card: $0) }
        .sheet(isPresented: $addingCard) { CardEditorView(deck: deck, card: nil) }
        .sheet(isPresented: $importing) { ImportCardsSheet(deck: deck) }
        .sheet(item: $session) { ActiveReviewView(session: $0) }
        .onChange(of: deck.workspaceType) { _, _ in tab = 0 }
    }

    // MARK: Toolbar
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if section == 1 && !queue.isEmpty {
                Button { start(queue, title: deck.title, schedules: true) } label: {
                    Label("Study \(queue.count)", systemImage: "play.fill")
                }
            }
            Button {
                if section == 0 {
                    let n = NoteDocument()
                    modelContext.insert(n)
                    n.deck = deck
                    openNote = n
                } else { addingCard = true }
            } label: { Label(section == 0 ? "New Document" : "New Flashcard", systemImage: "plus") }
        }
        if showsCards {
            ToolbarItem(placement: .automatic) {
                Menu {
                    Button { start(deck.allCards, title: deck.title + " · Practice", schedules: false, shuffled: true) } label: {
                        Label("Practice all cards", systemImage: "shuffle")
                    }
                    .disabled(deck.allCards.isEmpty)
                    Button { start(deck.allCards.filter { $0.isStarred }, title: deck.title + " · Starred", schedules: false, shuffled: true) } label: {
                        Label("Practice starred", systemImage: "star")
                    }
                    .disabled(!deck.allCards.contains { $0.isStarred })
                    Button { start(deck.allCards.filter { $0.lapses > 0 }, title: deck.title + " · Trouble spots", schedules: false, shuffled: true) } label: {
                        Label("Practice trouble spots", systemImage: "exclamationmark.triangle")
                    }
                    .disabled(!deck.allCards.contains { $0.lapses > 0 })
                    Divider()
                    Picker("Show", selection: $filter) {
                        ForEach(CardFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Divider()
                    Button { importing = true } label: { Label("Import cards from text", systemImage: "square.and.arrow.down") }
                    ShareLink(item: CardParser.export(deck.allCards)) { Label("Export cards", systemImage: "square.and.arrow.up") }
                        .disabled(deck.allCards.isEmpty)
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
    }

    private func start(_ list: [Flashcard], title: String, schedules: Bool, shuffled: Bool = false) {
        guard !list.isEmpty else { return }
        session = StudySession(title: title, cards: shuffled ? list.shuffled() : list, schedules: schedules)
    }

    // MARK: Empty state
    @ViewBuilder private var emptyState: some View {
        if (section == 0 && notes.isEmpty) || (section == 1 && cards.isEmpty) {
            if section == 1 && filter != .all && search.isEmpty && !deck.allCards.isEmpty {
                ContentUnavailableView {
                    Label("No \(filter.rawValue.lowercased())", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("No cards match this filter right now.")
                } actions: {
                    Button("Show all cards") { filter = .all }
                }
            } else if search.isEmpty {
                ContentUnavailableView {
                    Label(section == 0 ? "No documents yet" : "No flashcards yet", systemImage: section == 0 ? "doc.text" : "rectangle.stack")
                } description: {
                    Text(section == 0 ? "Write class notes, summaries or essays." : "Add cards one at a time, or paste a whole list at once.")
                } actions: {
                    Button(section == 0 ? "New Document" : "New Flashcard") {
                        if section == 0 {
                            let n = NoteDocument(); modelContext.insert(n); n.deck = deck; openNote = n
                        } else { addingCard = true }
                    }
                    .buttonStyle(.borderedProminent)
                    if section == 1 { Button("Import from text") { importing = true } }
                }
            } else {
                ContentUnavailableView.search(text: search)
            }
        }
    }

    // MARK: Documents
    @ViewBuilder private var noteRows: some View {
        ForEach(notes) { note in
            Button { openNote = note } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(note.displayTitle).font(.system(.headline, design: .serif)).foregroundColor(scheme.ink).lineLimit(1)
                    Text(note.body.isEmpty ? "Empty document" : note.body.replacingOccurrences(of: "\n", with: " "))
                        .font(.subheadline).foregroundColor(scheme.softInk).lineLimit(2)
                    Text("\(note.wordCount) words · edited \(note.modifiedAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))")
                        .font(.caption2).foregroundColor(scheme.softInk.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .surface(scheme)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .cardRow()
            .contextMenu {
                Button { duplicate(note) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Button(role: .destructive) { withAnimation(.snappy) { modelContext.delete(note) } } label: { Label("Delete", systemImage: "trash") }
            }
            .swipeActions {
                Button(role: .destructive) { withAnimation(.snappy) { modelContext.delete(note) } } label: { Label("Delete", systemImage: "trash") }
            }
        }
    }

    private func duplicate(_ note: NoteDocument) {
        let copy = NoteDocument(title: note.title.isEmpty ? "" : note.title + " copy")
        copy.body = note.body
        copy.richData = note.richData
        copy.fontSize = note.fontSize
        modelContext.insert(copy)
        copy.deck = deck
    }

    // MARK: Flashcards
    @ViewBuilder private var cardRows: some View {
        if search.isEmpty && !deck.allCards.isEmpty {
            statsHeader.cardRow()
        }
        ForEach(cards) { card in
            Button { editingCard = card } label: { cardLabel(card) }
                .buttonStyle(PressableStyle())
                .cardRow()
                .contextMenu {
                    Button { editingCard = card } label: { Label("Edit", systemImage: "pencil") }
                    Button { card.isStarred.toggle() } label: {
                        Label(card.isStarred ? "Remove star" : "Star", systemImage: card.isStarred ? "star.slash" : "star")
                    }
                    Button { card.resetProgress() } label: { Label("Reset progress", systemImage: "arrow.counterclockwise") }
                    Divider()
                    Button(role: .destructive) { withAnimation(.snappy) { modelContext.delete(card) } } label: { Label("Delete", systemImage: "trash") }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { withAnimation(.snappy) { modelContext.delete(card) } } label: { Label("Delete", systemImage: "trash") }
                }
                .swipeActions(edge: .leading) {
                    Button { card.isStarred.toggle() } label: { Label("Star", systemImage: "star") }.tint(scheme.gradeHard)
                }
        }
    }

    private func cardLabel(_ card: Flashcard) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule().fill(masteryColor(card)).frame(width: 4)
            VStack(alignment: .leading, spacing: 5) {
                Text(card.promptText).font(.headline).foregroundColor(scheme.ink).lineLimit(2)
                Text(card.isCloze ? (card.back.isEmpty ? "Fill in the blank" : card.back) : card.back)
                    .font(.subheadline).foregroundColor(scheme.softInk).lineLimit(2)
                HStack(spacing: 8) {
                    Text(dueText(card)).font(.caption2.bold())
                        .foregroundColor(card.isDue ? scheme.accent : scheme.softInk.opacity(0.9))
                    if card.isLeech {
                        Label("Leech", systemImage: "exclamationmark.triangle.fill").font(.caption2.bold())
                            .foregroundStyle(scheme.gradeForgot)
                    }
                }
            }
            Spacer(minLength: 8)
            if card.isStarred { Image(systemName: "star.fill").foregroundStyle(scheme.gradeHard).font(.subheadline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .surface(scheme)
        .contentShape(Rectangle())
    }

    private func masteryColor(_ card: Flashcard) -> Color {
        switch card.mastery {
        case .new: return scheme.softInk.opacity(0.3)
        case .learning: return scheme.gradeHard
        case .mastered: return scheme.accent
        }
    }

    private func dueText(_ card: Flashcard) -> String {
        if card.mastery == .new { return "New" }
        if card.isDue { return "Due now" }
        return "Next review " + card.dueDate.formatted(.relative(presentation: .named))
    }

    private var statsHeader: some View {
        let all = deck.allCards
        let newCount = all.filter { $0.mastery == .new }.count
        let learning = all.filter { $0.mastery == .learning }.count
        let mastered = all.filter { $0.mastery == .mastered }.count
        let due = queue.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 0) {
                miniStat(newCount, "New", scheme.softInk)
                miniStat(learning, "Learning", scheme.gradeHard)
                miniStat(mastered, "Mastered", scheme.accent)
                miniStat(due, "Due", scheme.ink)
            }
            MasteryBar(new: newCount, learning: learning, mastered: mastered)
            Button {
                if due > 0 { start(queue, title: deck.title, schedules: true) }
                else { start(all, title: deck.title + " · Practice", schedules: false, shuffled: true) }
            } label: {
                Label(due > 0 ? "Study \(due) due" : "Practice all cards", systemImage: due > 0 ? "play.fill" : "shuffle")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(deck.color(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(scheme.onAccent)
            }
            .buttonStyle(PressableStyle())
        }
        .padding(16)
        .surface(scheme, radius: 18)
    }

    private func miniStat(_ value: Int, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.system(.title3, design: .rounded).bold().monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundColor(scheme.softInk)
        }
        .frame(maxWidth: .infinity)
    }
}
