import SwiftUI
import SwiftData

/// Word-style document editor. What you see is what you get: formatting appears as you type,
/// the ribbon changes the font, size, colour and alignment of the selected text, and the
/// document autosaves to the device as rich text.
struct NoteEditorView: View {
    @Bindable var note: NoteDocument
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var rt = RichTextController()
    @State private var fmt = FormatState()
    @State private var textColor: Color = .red
    @State private var message: String?
    @FocusState private var titleFocused: Bool

    private let highlights: [(name: String, color: Color)] = [
        ("Yellow", Color(red: 1.0, green: 0.92, blue: 0.45)), ("Green", Color(red: 0.70, green: 0.92, blue: 0.62)),
        ("Pink", Color(red: 1.0, green: 0.75, blue: 0.82)), ("Blue", Color(red: 0.68, green: 0.85, blue: 1.0)),
        ("Orange", Color(red: 1.0, green: 0.78, blue: 0.50))
    ]

    var body: some View {
        VStack(spacing: 0) {
            ribbon
            Divider()
            page
                #if os(iOS)
                .padding(.horizontal, 10).padding(.vertical, 12)
                #else
                .padding(.horizontal, 24).padding(.vertical, 20)
                #endif
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(scheme.canvas)
            Divider()
            statusBar
        }
        .navigationTitle(note.displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if note.deck?.workspaceType != "Notes" {
                        Button { makeFlashcards() } label: { Label("Make flashcards from \"term :: answer\" lines", systemImage: "rectangle.stack.badge.plus") }
                    }
                    ShareLink(item: "\(note.displayTitle)\n\n\(note.body)") { Label("Share text", systemImage: "square.and.arrow.up") }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
        .onAppear {
            rt.onSave = { data, text in
                note.richData = data
                if note.body != text { note.body = text }
                note.modifiedAt = Date()
                try? modelContext.save()
            }
            if note.title.isEmpty && note.body.isEmpty { titleFocused = true }
        }
        .onReceive(rt.$fmt) { fmt = $0 }
        .onDisappear { rt.flush() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { rt.flush() } }
        .onChange(of: note.title) { _, _ in note.modifiedAt = Date() }
        .onChange(of: textColor) { _, c in rt.setColor(PColor(c)) }
        .alert("Flashcards", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    // MARK: Page (title and body share the same left edge)
    private var page: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Document title", text: $note.title, axis: .vertical)
                .font(.system(size: 32, weight: .bold, design: .serif))
                .foregroundColor(scheme.ink)
                .textFieldStyle(.plain)
                .focused($titleFocused)
                .onSubmit { rt.focus() }
            Divider()
            RichTextEditor(controller: rt, data: note.richData, fallback: note.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #if os(iOS)
        .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 4)
        #else
        .padding(.horizontal, 48).padding(.top, 36).padding(.bottom, 8)
        #endif
        .frame(maxWidth: 800, maxHeight: .infinity, alignment: .topLeading)
        .background(scheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(scheme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.10), radius: 12, y: 4)
    }

    // MARK: Ribbon
    private var ribbon: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(DocStyle.allCases) { s in Button(s.rawValue) { rt.apply(s) } }
                } label: { chip("Styles", icon: "textformat", width: 84) }

                Menu {
                    ForEach(FontTools.featured.filter { FontTools.families.contains($0) }, id: \.self) { f in Button(f) { rt.setFamily(f) } }
                    Divider()
                    Menu("All Fonts") { ForEach(FontTools.families, id: \.self) { f in Button(f) { rt.setFamily(f) } } }
                } label: { chip(fmt.family, icon: nil, width: 132) }

                tool("minus", "Smaller text") { rt.bumpSize(-1) }
                Menu {
                    ForEach(FontTools.sizes, id: \.self) { s in Button("\(Int(s))") { rt.setSize(s) } }
                } label: { chip("\(Int(fmt.size))", icon: nil, width: 46) }
                tool("plus", "Larger text") { rt.bumpSize(1) }
                separator

                tool("bold", "Bold (⌘B)", active: fmt.bold, key: "b") { rt.toggleBold() }
                tool("italic", "Italic (⌘I)", active: fmt.italic, key: "i") { rt.toggleItalic() }
                tool("underline", "Underline (⌘U)", active: fmt.underline, key: "u") { rt.toggleUnderline() }
                tool("strikethrough", "Strikethrough", active: fmt.strike) { rt.toggleStrike() }
                tool("textformat.superscript", "Superscript", active: fmt.superscript) { rt.toggleSuperscript() }
                tool("textformat.subscript", "Subscript", active: fmt.subscripted) { rt.toggleSubscript() }
                ColorPicker("Text colour", selection: $textColor, supportsOpacity: false).labelsHidden().frame(width: 34, height: 30)
                Menu {
                    ForEach(highlights, id: \.name) { h in Button(h.name) { rt.setHighlight(PColor(h.color)) } }
                    Divider()
                    Button("No highlight") { rt.setHighlight(nil) }
                } label: { iconChip("highlighter") }
                separator

                tool("text.alignleft", "Align left", active: fmt.alignment == .left || fmt.alignment == .natural) { rt.setAlignment(.left) }
                tool("text.aligncenter", "Centre", active: fmt.alignment == .center) { rt.setAlignment(.center) }
                tool("text.alignright", "Align right", active: fmt.alignment == .right) { rt.setAlignment(.right) }
                tool("text.justify", "Justify", active: fmt.alignment == .justified) { rt.setAlignment(.justified) }
                separator

                tool("list.bullet", "Bulleted list", active: fmt.list == .bullet) { rt.toggleList(.bullet) }
                tool("list.number", "Numbered list", active: fmt.list == .number) { rt.toggleList(.number) }
                tool("decrease.indent", "Decrease indent") { rt.indent(-28) }
                tool("increase.indent", "Increase indent") { rt.indent(28) }
                Menu {
                    ForEach([1.0, 1.15, 1.5, 2.0], id: \.self) { v in Button(v == 1 ? "Single" : "\(v.formatted())×") { rt.setLineSpacing(v) } }
                } label: { iconChip("arrow.up.and.down.text.horizontal") }
                Menu {
                    Button("Automatic") { rt.setDirection(.natural) }
                    Button("Left to right") { rt.setDirection(.leftToRight) }
                    Button("Right to left (Arabic, Hebrew…)") { rt.setDirection(.rightToLeft) }
                } label: { iconChip("globe") }
                separator

                tool("arrow.uturn.backward", "Undo (⌘Z)") { rt.undo() }
                tool("arrow.uturn.forward", "Redo") { rt.redo() }
                tool("eraser", "Clear formatting") { rt.clearFormatting() }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(scheme.paper)
    }

    private var separator: some View { Divider().frame(height: 20).padding(.horizontal, 2) }

    private func chip(_ text: String, icon: String?, width: CGFloat) -> some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.caption) }
            Text(text).lineLimit(1).font(.callout)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
        }
        .foregroundColor(scheme.ink)
        .frame(width: width, height: 30)
        .background(scheme.tint.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func iconChip(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundColor(scheme.ink)
            .frame(width: 34, height: 30)
            .background(scheme.tint.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func tool(_ icon: String, _ label: String, active: Bool = false, key: KeyEquivalent? = nil, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 34, height: 30)
                .foregroundColor(active ? scheme.onAccent : scheme.ink)
                .background(active ? scheme.accent : scheme.tint.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(label)
        .accessibilityLabel(label)
        return Group {
            if let key { button.keyboardShortcut(key, modifiers: .command) } else { button }
        }
    }

    private var statusBar: some View {
        let minutes = max(1, Int((Double(note.wordCount) / 220).rounded(.up)))
        return HStack {
            Text("\(note.wordCount) words · \(note.body.count) characters · \(minutes) min read")
            Spacer()
            Label("Saved on this device", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon).symbolRenderingMode(.hierarchical)
        }
        .font(.caption).foregroundColor(scheme.softInk)
        .padding(.horizontal, 16).padding(.vertical, 6).background(scheme.paper)
    }

    /// Creates flashcards from every "term :: answer" line in this document.
    private func makeFlashcards() {
        rt.flush()
        guard let deck = note.deck else { return }
        let pairs = CardParser.parse(note.body)
        guard !pairs.isEmpty else {
            message = "No lines like \"Term :: Answer\" were found. Write one per line and try again."
            return
        }
        let existing = Set(deck.allCards.map { $0.front.lowercased() })
        var added = 0
        for pair in pairs where !existing.contains(pair.front.lowercased()) {
            let c = Flashcard(front: pair.front, back: pair.back)
            modelContext.insert(c)
            c.deck = deck
            added += 1
        }
        let skipped = pairs.count - added
        if added == 0 { message = "All \(pairs.count) cards already exist in this notebook." }
        else {
            var text = "Added \(added) flashcard\(added == 1 ? "" : "s") to \"\(deck.title)\"."
            if skipped > 0 { text += " Skipped \(skipped) duplicate\(skipped == 1 ? "" : "s")." }
            message = text
        }
    }
}
