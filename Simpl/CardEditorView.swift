import SwiftUI
import SwiftData

// MARK: - Card editor
struct CardEditorView: View {
    let deck: Deck
    let card: Flashcard?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @State private var front = ""
    @State private var back = ""
    @State private var addedCount = 0
    @FocusState private var focus: Field?

    private enum Field { case front, back }

    private var canSave: Bool {
        let hasFront = !front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasBack = !back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasFront && (hasBack || Cloze.contains(front))
    }
    private var isCloze: Bool { Cloze.contains(front) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(addedCount > 0 ? "Done" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text(card == nil ? "New Flashcard" : "Edit Flashcard").font(.headline)
                Spacer()
                Button("Save") { save(); dismiss() }.keyboardShortcut(.return, modifiers: .command).bold().disabled(!canSave)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(scheme.paper)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    field("Question", "What do you want to remember?", $front, .front)
                    Label(isCloze ? "Fill-in-the-blank card: the hidden text becomes [\u{2026}] during review."
                                  : "Tip: write {{c1::the answer}} inside a sentence to make a fill-in-the-blank card.",
                          systemImage: isCloze ? "checkmark.circle.fill" : "lightbulb")
                        .font(.caption).foregroundColor(isCloze ? scheme.accent : scheme.softInk)
                        .padding(.top, -10)
                    field(isCloze ? "Extra (optional)" : "Answer", isCloze ? "Anything to show with the answer" : "The answer", $back, .back)
                    if card == nil {
                        VStack(alignment: .leading, spacing: 6) {
                            Button { save(); front = ""; back = ""; focus = .front } label: {
                                Label("Save and add another", systemImage: "plus.circle.fill")
                                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(deck.color(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(scheme.onAccent)
                            }
                            .buttonStyle(PressableStyle()).disabled(!canSave).opacity(canSave ? 1 : 0.5)
                            .keyboardShortcut(.return, modifiers: [.command, .shift])
                            if addedCount > 0 {
                                Text("\(addedCount) card\(addedCount == 1 ? "" : "s") added so far.").font(.caption).foregroundColor(scheme.softInk)
                            }
                        }
                    } else if let card {
                        VStack(spacing: 0) {
                            Toggle("Starred", isOn: Binding(get: { card.isStarred }, set: { card.isStarred = $0 })).padding(14)
                            if card.state != 0 {
                                Divider()
                                Button("Reset progress") { card.resetProgress() }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                            }
                            Divider()
                            Button("Delete flashcard", role: .destructive) { modelContext.delete(card); dismiss() }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        }
                        .buttonStyle(.plain).surface(scheme, radius: 14)
                    }
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
        }
        .background(scheme.canvas)
        .onAppear { front = card?.front ?? ""; back = card?.back ?? ""; focus = .front }
        #if os(macOS)
        .frame(width: 520, height: 520)
        #else
        .presentationDetents([.large])
        #endif
    }

    private func field(_ name: String, _ prompt: String, _ text: Binding<String>, _ f: Field) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.caption.weight(.semibold)).foregroundColor(scheme.softInk)
            TextField(prompt, text: text, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(3...10).focused($focus, equals: f)
                .padding(14).frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                .surface(scheme, radius: 14)
        }
    }

    private func save() {
        guard canSave else { return }
        let f = front.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = back.trimmingCharacters(in: .whitespacesAndNewlines)
        if let card {
            card.front = f; card.back = b
        } else {
            let c = Flashcard(front: f, back: b)
            modelContext.insert(c)
            c.deck = deck
            addedCount += 1
        }
        try? modelContext.save()
    }
}

// MARK: - Import cards from pasted text
struct ImportCardsSheet: View {
    let deck: Deck
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @State private var text = ""

    var body: some View {
        let parsed = CardParser.parse(text)
        return NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paste one card per line like this:")
                    .font(.subheadline).foregroundColor(scheme.softInk)
                Text("Capital of Australia :: Canberra")
                    .font(.system(.footnote, design: .monospaced))
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(scheme.tint.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("A tab also works, so you can paste straight from a spreadsheet. Lines with {{c1::hidden text}} become fill-in-the-blank cards.")
                    .font(.caption).foregroundColor(scheme.softInk)
                TextEditor(text: $text)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .surface(scheme, radius: 12)
                    .frame(minHeight: 180)
                HStack {
                    Image(systemName: parsed.isEmpty ? "info.circle" : "checkmark.circle.fill")
                        .foregroundStyle(parsed.isEmpty ? scheme.softInk : scheme.accent)
                    Text(parsed.isEmpty ? "No cards found yet" : "\(parsed.count) card\(parsed.count == 1 ? "" : "s") ready to import")
                        .font(.subheadline.weight(.medium))
                }
            }
            .padding()
            .background(scheme.canvas)
            .navigationTitle("Import Cards")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        for pair in parsed {
                            let c = Flashcard(front: pair.front, back: pair.back)
                            modelContext.insert(c)
                            c.deck = deck
                        }
                        try? modelContext.save()
                        dismiss()
                    }
                    .disabled(parsed.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 460)
        #endif
    }
}
