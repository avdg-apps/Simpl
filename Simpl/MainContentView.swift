import SwiftUI
import SwiftData

struct MainContentView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var modelContext
    @Query private var allDecks: [Deck]
    @Query(sort: \ReviewLog.date) private var logs: [ReviewLog]
    @AppStorage("newPerDay") private var newPerDay = 20
    @State private var showingSettings = false

    @State private var selectedDeckID: UUID?
    @State private var showingAddDeck = false
    @State private var renameTarget: Deck?
    @State private var renameText = ""
    @State private var deleteTarget: Deck?

    /// Stands in for the "Home" row in the sidebar selection.
    private static let homeID = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()

    private var decks: [Deck] {
        allDecks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
    private var selectedDeck: Deck? { decks.first { $0.id == selectedDeckID } }
    private var totalDue: Int { StudyQueue.build(decks.flatMap { $0.allCards }, logs: logs, newLimit: newPerDay).count }
    private func dueNow(_ deck: Deck) -> Int { StudyQueue.build(deck.allCards, logs: logs, newLimit: newPerDay).count }

    var body: some View {
        NavigationSplitView {
            sidebar
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 360)
                #endif
        } detail: {
            NavigationStack {
                if let deck = selectedDeck {
                    DeckDetailView(deck: deck).id(deck.id)
                } else {
                    HomeView(decks: decks, logs: logs,
                             onOpen: { selectedDeckID = $0.id },
                             onNew: { showingAddDeck = true })
                }
            }
        }
        .tint(scheme.accent)
        .sheet(isPresented: $showingAddDeck) { NewNotebookSheet { selectedDeckID = $0.id } }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .alert("Rename notebook", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Notebook name", text: $renameText)
            Button("Save") {
                let t = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { renameTarget?.title = t }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) { renameTarget = nil }
        }
        .confirmationDialog("Delete \"\(deleteTarget?.title ?? "this notebook")\" and everything in it?",
                            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                            titleVisibility: .visible) {
            Button("Delete notebook", role: .destructive) {
                if let d = deleteTarget {
                    if selectedDeckID == d.id { selectedDeckID = nil }
                    withAnimation(.snappy) { modelContext.delete(d) }
                }
                deleteTarget = nil
            }
        } message: {
            Text("This also deletes its documents and flashcards. It can't be undone.")
        }
    }

    // MARK: Sidebar
    private var sidebar: some View {
        List(selection: $selectedDeckID) {
            HStack(spacing: 12) {
                Image(systemName: "house.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(scheme.onAccent)
                    .frame(width: 30, height: 30)
                    .background(scheme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text("Home").font(.body.weight(.medium))
                Spacer()
                if totalDue > 0 { CountPill(count: totalDue) }
            }
            .tag(Self.homeID)

            Section("Notebooks") {
                ForEach(decks) { deck in
                    HStack(spacing: 12) {
                        DeckBadge(deck: deck, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deck.title).font(.body.weight(.medium)).lineLimit(1)
                            Text(deck.summary).font(.caption).foregroundColor(scheme.softInk).lineLimit(1)
                        }
                        Spacer()
                        if dueNow(deck) > 0 { CountPill(count: dueNow(deck), color: deck.color(scheme)) }
                    }
                    .tag(deck.id)
                    .contextMenu {
                        Button { renameText = deck.title; renameTarget = deck } label: { Label("Rename", systemImage: "pencil") }
                        Menu {
                            ForEach(0..<DeckPalette.count, id: \.self) { i in
                                Button(DeckPalette.names[i]) { deck.colorIndex = i }
                            }
                        } label: { Label("Colour", systemImage: "paintpalette") }
                        Divider()
                        Button(role: .destructive) { deleteTarget = deck } label: { Label("Delete", systemImage: "trash") }
                    }
                    .swipeActions {
                        Button(role: .destructive) { deleteTarget = deck } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                if decks.isEmpty {
                    Text("No notebooks yet. Tap + to create one.")
                        .font(.callout).foregroundColor(scheme.softInk)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle("Simpl")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingAddDeck = true } label: { Label("New Notebook", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
                    .help("New notebook (⌘N)")
            }
            ToolbarItem(placement: .automatic) {
                Button { showingSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .keyboardShortcut(",", modifiers: .command)
                    .help("Settings (⌘,)")
            }
        }
    }
}

// MARK: - New notebook
struct NewNotebookSheet: View {
    var onCreate: (Deck) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @State private var title = ""
    @State private var type = "Both"
    @State private var colorIndex = 0
    @FocusState private var nameFocused: Bool

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var chosen: Color { DeckPalette.color(colorIndex, scheme) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("New Notebook").font(.headline)
                Spacer()
                Button("Create") { create() }.keyboardShortcut(.defaultAction).bold().disabled(trimmed.isEmpty)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(scheme.paper)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("Name") {
                        TextField("e.g. Year 8 Maths revision", text: $title)
                            .textFieldStyle(.plain).focused($nameFocused).onSubmit { create() }
                            .padding(12).surface(scheme, radius: 12)
                    }
                    section("What will it hold?") {
                        HStack(spacing: 10) {
                            typeCard("Notes", "doc.text.fill", "Documents", "Word-style writing")
                            typeCard("Flashcards", "rectangle.stack.fill", "Flashcards", "Question and answer cards")
                            typeCard("Both", "books.vertical.fill", "Both", "Notes and cards together")
                        }
                    }
                    section("Colour") {
                        HStack(spacing: 14) {
                            ForEach(0..<DeckPalette.count, id: \.self) { i in
                                Button { colorIndex = i } label: {
                                    Circle().fill(DeckPalette.color(i, scheme)).frame(width: 30, height: 30)
                                        .overlay(Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(scheme.onAccent).opacity(colorIndex == i ? 1 : 0))
                                        .overlay(Circle().stroke(scheme.ink.opacity(colorIndex == i ? 0.35 : 0), lineWidth: 2).padding(-4))
                                }
                                .buttonStyle(.plain).accessibilityLabel(DeckPalette.names[i])
                            }
                        }
                        .animation(.easeOut(duration: 0.15), value: colorIndex)
                    }
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
        }
        .background(scheme.canvas)
        .onAppear { nameFocused = true }
        #if os(macOS)
        .frame(width: 520, height: 500)
        #else
        .presentationDetents([.large])
        #endif
    }

    private func section<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.caption.weight(.semibold)).foregroundColor(scheme.softInk)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func typeCard(_ tag: String, _ icon: String, _ name: String, _ detail: String) -> some View {
        let selected = type == tag
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { type = tag } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(name).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption2).foregroundColor(scheme.softInk).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            }
            .foregroundColor(selected ? chosen : scheme.ink)
            .frame(maxWidth: .infinity).padding(.vertical, 14).padding(.horizontal, 6)
            .background(selected ? chosen.opacity(0.14) : scheme.paper, in: shape)
            .overlay(shape.stroke(selected ? chosen : scheme.hairline, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(PressableStyle())
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        let d = Deck(title: trimmed, workspaceType: type, colorIndex: colorIndex)
        modelContext.insert(d)
        try? modelContext.save()
        onCreate(d)
        dismiss()
    }
}
