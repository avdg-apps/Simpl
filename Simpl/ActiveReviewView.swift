import SwiftUI
import SwiftData
import AVFoundation
import NaturalLanguage
#if os(iOS)
import PencilKit
#endif

/// A set of cards to work through. `schedules == false` is practice mode: nothing is rescheduled.
struct StudySession: Identifiable {
    let id = UUID()
    let title: String
    let cards: [Flashcard]
    let schedules: Bool
}

struct ActiveReviewView: View {
    let session: StudySession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme

    private struct Entry {
        let card: Flashcard
        let snapshot: FlashcardSnapshot
        let log: ReviewLog?
        let rating: Int
        let finished: Bool
    }

    @State private var queue: [Flashcard] = []
    @State private var flipped = false
    @State private var total = 0
    @State private var done = 0
    @State private var history: [Entry] = []
    @State private var counts = [0, 0, 0, 0]      // forgot, hard, good, easy
    @State private var endedAt: Date?
    @State private var startedAt = Date()
    @State private var loaded = false
    @State private var ring = 0.0
    @State private var drag: CGSize = .zero
    #if os(iOS)
    @State private var canvasView = PKCanvasView()
    @State private var showScratch = false
    #endif
    private static let synthesizer = AVSpeechSynthesizer()

    private var current: Flashcard? { queue.first }
    private var progress: Double { total == 0 ? 0 : Double(done) / Double(total) }

    var body: some View {
        NavigationStack {
            Group {
                if let card = current {
                    sessionBody(card)
                } else if loaded {
                    summary
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(scheme.canvas.ignoresSafeArea())
            .navigationTitle(session.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbarContent }
        }
        .onAppear {
            guard !loaded else { return }
            queue = session.cards
            total = session.cards.count
            startedAt = Date()
            loaded = true
            if queue.isEmpty { endedAt = Date() }
        }
        .onDisappear { Self.synthesizer.stopSpeaking(at: .immediate) }
        .sensoryFeedback(.selection, trigger: flipped)
        .sensoryFeedback(.impact(weight: .light), trigger: done)
        .sensoryFeedback(.success, trigger: endedAt)
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 640)
        #endif
    }

    // MARK: Toolbar
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if current != nil {
                Button { undo() } label: { Label("Undo last answer", systemImage: "arrow.uturn.backward") }
                    .disabled(history.isEmpty)
                    .keyboardShortcut("z", modifiers: .command)
                    .help("Undo last answer (⌘Z)")
                #if os(iOS)
                Button { showScratch.toggle() } label: {
                    Label("Scratchpad", systemImage: showScratch ? "pencil.circle.fill" : "pencil.circle")
                }
                #endif
            }
        }
    }

    // MARK: Session
    private func sessionBody(_ card: Flashcard) -> some View {
        VStack(spacing: 18) {
            progressHeader
            cardView(card)
                .id(card.id)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)))
            footer(card)
                .frame(height: 96, alignment: .top)
        }
        .padding(20)
        .frame(maxWidth: 560)
        .background(shortcutButtons)
    }

    private var progressHeader: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(scheme.tint)
                    Capsule().fill(scheme.accent).frame(width: max(8, geo.size.width * progress))
                }
            }
            .frame(height: 8)
            .animation(.snappy(duration: 0.35), value: done)
            HStack {
                Text("\(done) of \(total) done")
                Spacer()
                Text("\(queue.count) left")
                if !session.schedules { Text("· practice").foregroundColor(scheme.accent) }
            }
            .font(.caption.monospacedDigit()).foregroundColor(scheme.softInk)
        }
    }

    @ViewBuilder
    private func footer(_ card: Flashcard) -> some View {
        if flipped {
            VStack(spacing: 10) {
                Text("How well did you remember it? Or swipe the card.").font(.caption.bold()).foregroundColor(scheme.softInk)
                HStack(spacing: 10) {
                    gradeButton("Forgot", 1, scheme.gradeForgot, card)
                    gradeButton("Hard", 2, scheme.gradeHard, card)
                    gradeButton("Good", 3, scheme.gradeGood, card)
                    gradeButton("Easy", 4, scheme.gradeEasy, card)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
        } else {
            VStack(spacing: 10) {
            Button { flip() } label: {
                Text("Show answer")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(scheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(scheme.onAccent)
            }
            .buttonStyle(PressableStyle())
            #if os(macOS)
            Text("Space or Return to flip · 1–4 to grade")
                .font(.caption2).foregroundColor(scheme.softInk.opacity(0.8))
            #endif
            }
            .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
        }
    }

    private func gradeButton(_ title: String, _ rating: Int, _ color: Color, _ card: Flashcard) -> some View {
        Button { answer(rating) } label: {
            VStack(spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(session.schedules ? card.intervalLabel(for: rating) : (rating == 1 ? "again" : "got it"))
                    .font(.caption2).opacity(0.85)
            }
            .foregroundStyle(scheme.onAccent)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .keyboardShortcut(KeyEquivalent(Character("\(rating)")), modifiers: [])
        .accessibilityLabel("\(title), next review \(session.schedules ? card.intervalLabel(for: rating) : "later")")
    }

    /// Invisible buttons that give Space and Return their flip / "Good" behaviour on a keyboard.
    private var shortcutButtons: some View {
        ZStack {
            Button { flipped ? answer(3) : flip() } label: { EmptyView() }
                .keyboardShortcut(.space, modifiers: [])
            Button { flipped ? answer(3) : flip() } label: { EmptyView() }
                .keyboardShortcut(.return, modifiers: [])
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: Card
    private func cardView(_ card: Flashcard) -> some View {
        ZStack {
            face(card, back: false)
                .opacity(flipped ? 0 : 1)
                .allowsHitTesting(!flipped)
            face(card, back: true)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(flipped ? 1 : 0)
                .allowsHitTesting(flipped)
        }
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .overlay(alignment: .bottom) { swipeBadge }
        .offset(x: swipeX)
        .rotationEffect(.degrees(Double(swipeX) / 22), anchor: .bottom)
        .frame(maxWidth: .infinity, minHeight: 300, maxHeight: 480)
        .onTapGesture { if !flipped { flip() } }
        .simultaneousGesture(swipeGesture(for: card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(flipped ? "Answer: \(card.answerText)" : "Question: \(card.promptText)")
        .accessibilityHint(flipped ? "" : "Double tap to show the answer")
        .accessibilityAddTraits(.isButton)
    }

    /// Horizontal drag distance, only once the answer is showing.
    private var swipeX: CGFloat {
        (flipped && abs(drag.width) > abs(drag.height)) ? drag.width : 0
    }

    @ViewBuilder private var swipeBadge: some View {
        if abs(swipeX) > 24 {
            let good = swipeX > 0
            Label(good ? "Good" : "Forgot", systemImage: good ? "checkmark" : "arrow.counterclockwise")
                .font(.subheadline.bold())
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(good ? scheme.gradeGood : scheme.gradeForgot, in: Capsule())
                .foregroundStyle(scheme.onAccent)
                .opacity(min(1, Double(abs(swipeX)) / 110))
                .padding(.bottom, 18)
                .allowsHitTesting(false)
        }
    }

    private func swipeGesture(for card: Flashcard) -> some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                guard flipped else { return }
                drag = value.translation
            }
            .onEnded { value in
                let dx = value.translation.width
                guard flipped, abs(dx) > 110, abs(dx) > abs(value.translation.height) else {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.68)) { drag = .zero }
                    return
                }
                let rating = dx > 0 ? 3 : 1
                withAnimation(.easeIn(duration: 0.18)) { drag = CGSize(width: dx > 0 ? 700 : -700, height: 0) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { drag = .zero }
                    if queue.first === card { answer(rating) }
                }
            }
    }

    private func face(_ card: Flashcard, back: Bool) -> some View {
        let text = back ? card.answerText : card.promptText
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(back ? "ANSWER" : "QUESTION")
                    .font(.caption2.bold()).tracking(1.2)
                    .foregroundColor(back ? scheme.accent : scheme.softInk)
                Spacer()
                Button { card.isStarred.toggle() } label: {
                    Image(systemName: card.isStarred ? "star.fill" : "star")
                        .foregroundStyle(card.isStarred ? scheme.gradeHard : scheme.softInk)
                }
                .buttonStyle(.plain).accessibilityLabel(card.isStarred ? "Remove star" : "Star this card")
                Button { speak(text) } label: { Image(systemName: "speaker.wave.2.fill").foregroundStyle(scheme.softInk) }
                    .buttonStyle(.plain).accessibilityLabel("Read aloud")
            }
            .padding(.horizontal, 20).padding(.top, 18)
            Spacer(minLength: 8)
            ScrollView {
                Text(text)
                    .font(.system(size: fontSize(for: text), weight: .medium, design: .serif))
                    .foregroundColor(scheme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .textSelection(.enabled)
            }
            .scrollBounceBehavior(.basedOnSize)
            Spacer(minLength: 8)
            #if os(iOS)
            if !back && showScratch {
                SketchPadView(canvasView: $canvasView).frame(height: 130)
                    .background(scheme.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16).padding(.bottom, 16)
            }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(back ? scheme.paper : scheme.tint, in: shape)
        .overlay(shape.stroke(back ? scheme.hairline : scheme.accent.opacity(0.35), lineWidth: back ? 1 : 1.5))
        .shadow(color: scheme.ink.opacity(0.10), radius: 16, y: 8)
    }

    private func fontSize(for text: String) -> CGFloat {
        switch text.count {
        case 0..<50: return 30
        case 50..<120: return 24
        case 120..<260: return 20
        default: return 17
        }
    }

    // MARK: Actions
    private func flip() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { flipped = true }
    }

    private func answer(_ rating: Int) {
        guard let card = queue.first, flipped else { return }
        let snap = card.snapshot()
        var log: ReviewLog?
        if session.schedules {
            card.grade(rating)
            let entry = ReviewLog(rating: rating, cardID: card.id, deckID: card.deck?.id, wasNew: snap.state == 0)
            modelContext.insert(entry)
            log = entry
            try? modelContext.save()
        }
        let requeue = rating == 1
        Self.synthesizer.stopSpeaking(at: .immediate)
        withAnimation(.snappy(duration: 0.32)) {
            queue.removeFirst()
            if requeue { queue.insert(card, at: min(3, queue.count)) } else { done += 1 }
            counts[rating - 1] += 1
            history.append(Entry(card: card, snapshot: snap, log: log, rating: rating, finished: !requeue))
            flipped = false
            drag = .zero
            clearSketch()
        }
        if queue.isEmpty { endedAt = Date() }
    }

    private func undo() {
        guard let entry = history.popLast() else { return }
        if session.schedules {
            entry.card.restore(entry.snapshot)
            if let log = entry.log { modelContext.delete(log) }
            try? modelContext.save()
        }
        withAnimation(.snappy(duration: 0.32)) {
            queue.removeAll { $0 === entry.card }
            queue.insert(entry.card, at: 0)
            if entry.finished { done -= 1 }
            counts[entry.rating - 1] -= 1
            flipped = true
        }
        endedAt = nil
    }

    private func clearSketch() {
        #if os(iOS)
        canvasView.drawing = PKDrawing()
        #endif
    }

    private func speak(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        let detected = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
        u.voice = detected.flatMap { AVSpeechSynthesisVoice(language: $0) } ?? AVSpeechSynthesisVoice(language: "en-AU") ?? AVSpeechSynthesisVoice(language: "en-US")
        Self.synthesizer.stopSpeaking(at: .immediate)
        Self.synthesizer.speak(u)
    }

    // MARK: Summary
    private var summary: some View {
        let answered = counts.reduce(0, +)
        let recalled = answered - counts[0]
        let accuracy = answered == 0 ? 0.0 : Double(recalled) / Double(answered)
        let seconds = Int((endedAt ?? Date()).timeIntervalSince(startedAt))
        return VStack(spacing: 22) {
            if total == 0 {
                ContentUnavailableView("Nothing to review", systemImage: "checkmark.seal.fill",
                                       description: Text(session.schedules ? "No cards are due right now. Check back later." : "There are no cards to practise."))
            } else {
                ZStack {
                    Circle().stroke(scheme.tint, lineWidth: 14)
                    Circle().trim(from: 0, to: ring)
                        .stroke(scheme.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text("\(Int((accuracy * 100).rounded()))%")
                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        Text("recalled").font(.caption).foregroundColor(scheme.softInk)
                    }
                }
                .frame(width: 160, height: 160)
                .onAppear { withAnimation(.easeOut(duration: 1.0).delay(0.2)) { ring = accuracy } }
                .staggeredAppear(0)

                VStack(spacing: 6) {
                    Text("Session complete").font(.system(.title, design: .serif).bold())
                    Text("\(total) card\(total == 1 ? "" : "s") in \(seconds / 60)m \(seconds % 60)s")
                        .foregroundColor(scheme.softInk)
                }
                .staggeredAppear(1)

                HStack(spacing: 10) {
                    tally("Forgot", counts[0], scheme.gradeForgot)
                    tally("Hard", counts[1], scheme.gradeHard)
                    tally("Good", counts[2], scheme.gradeGood)
                    tally("Easy", counts[3], scheme.gradeEasy)
                }
                .frame(maxWidth: 420)
                .staggeredAppear(2)
            }
            Button { dismiss() } label: {
                Text("Done").font(.headline).frame(maxWidth: 260).padding(.vertical, 14)
                    .background(scheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(scheme.onAccent)
            }
            .buttonStyle(PressableStyle())
            .keyboardShortcut(.defaultAction)
            .staggeredAppear(3)
        }
        .padding(24)
        .foregroundColor(scheme.ink)
        .overlay {
            if total > 0 && accuracy >= 0.6 {
                ConfettiView(colors: [scheme.gradeGood, scheme.gradeHard, scheme.gradeEasy, scheme.gradeForgot, scheme.accent])
            }
        }
    }

    private func tally(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(value)").font(.system(.title3, design: .rounded).bold().monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundColor(scheme.softInk)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .surface(scheme, radius: 14)
    }
}

#if os(iOS)
struct SketchPadView: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.drawingPolicy = .anyInput
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.tool = PKInkingTool(.pen, color: UIColor.label.withAlphaComponent(0.7), width: 2)
        return canvasView
    }
    func updateUIView(_ uiView: PKCanvasView, context: Context) {}
}
#endif
