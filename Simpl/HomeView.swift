import SwiftUI
import SwiftData

/// The dashboard shown when no notebook is selected.
struct HomeView: View {
    let decks: [Deck]
    let logs: [ReviewLog]
    var onOpen: (Deck) -> Void
    var onNew: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var session: StudySession?
    @State private var barsIn = false
    @State private var flameBump = false
    @AppStorage("newPerDay") private var newPerDay = 20
    @AppStorage("dailyGoal") private var dailyGoal = 20

    private var allCards: [Flashcard] { decks.flatMap { $0.allCards } }
    private var dueCards: [Flashcard] { StudyQueue.build(allCards, logs: logs, newLimit: newPerDay) }
    /// Cards that are due but held back today by the new-card limit.
    private var heldBack: Int { allCards.filter { $0.isDue }.count - dueCards.count }
    private var totalCards: Int { decks.reduce(0) { $0 + ($1.cards?.count ?? 0) } }
    private var totalDocs: Int { decks.reduce(0) { $0 + ($1.notes?.count ?? 0) } }
    private var mastered: Int { decks.reduce(0) { $0 + $1.masteredCount } }
    private var streak: Int { StudyStats.streak(logs) }
    private var today: Int { StudyStats.today(logs) }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Still up?"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text(greeting)
                    .font(.system(.largeTitle, design: .serif).bold())
                    .foregroundColor(scheme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .staggeredAppear(0)

                if decks.isEmpty { welcome.staggeredAppear(1) } else {
                    hero.staggeredAppear(1)
                    statRow.staggeredAppear(2)
                    barCard("This week", "\(StudyStats.lastDays(7, logs: logs).reduce(0) { $0 + $1.count }) reviews",
                            StudyStats.lastDays(7, logs: logs)).staggeredAppear(3)
                    barCard("Coming up", "next 7 days", StudyStats.forecast(allCards, days: 7)).staggeredAppear(4)
                    notebooks.staggeredAppear(5)
                }
            }
            .padding(24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .foregroundColor(scheme.ink)
        .background(scheme.canvas.ignoresSafeArea())
        .navigationTitle("Home")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $session) { ActiveReviewView(session: $0) }
        .onAppear {
            flameBump.toggle()
            withAnimation(.smooth(duration: 0.8).delay(0.35)) { barsIn = true }
        }
    }

    // MARK: Welcome (no notebooks yet)
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 34)).foregroundStyle(scheme.accent)
            Text("Write notes. Build flashcards. Review a little every day.")
                .font(.system(.title2, design: .serif).weight(.semibold))
            Text("Notebooks hold Word-style documents and flashcards that come back just before you'd forget them.")
                .foregroundColor(scheme.softInk)
            Button(action: onNew) {
                Label("Create your first notebook", systemImage: "plus")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(scheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(scheme.onAccent)
            }
            .buttonStyle(PressableStyle())
        }
        .padding(24)
        .surface(scheme, radius: 24)
    }

    // MARK: Hero
    private var hero: some View {
        let due = dueCards
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(due.isEmpty ? "All caught up" : "\(due.count) card\(due.count == 1 ? "" : "s") to review")
                        .font(.system(size: 30, weight: .bold, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: due.count)
                    Text(heroSubtitle(due))
                        .foregroundColor(scheme.softInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                streakBadge
            }
            if dailyGoal > 0 { goalBar }
            if !due.isEmpty {
                Button { session = StudySession(title: "Due today", cards: due, schedules: true) } label: {
                    Label("Start reviewing", systemImage: "play.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(scheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(scheme.onAccent)
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(22)
        .background(
            LinearGradient(colors: [scheme.tint, scheme.paper], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(scheme.hairline, lineWidth: 1))
    }

    private var goalBar: some View {
        let done = min(today, dailyGoal)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(today >= dailyGoal ? "Daily goal reached" : "Daily goal").font(.caption.weight(.semibold))
                Spacer()
                Text("\(done) / \(dailyGoal)").font(.caption.monospacedDigit()).foregroundColor(scheme.softInk)
            }
            ProgressView(value: Double(done), total: Double(max(dailyGoal, 1))).tint(scheme.accent)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Daily goal, \(done) of \(dailyGoal) reviews")
    }

    private func heroSubtitle(_ due: [Flashcard]) -> String {
        if due.isEmpty {
            if heldBack > 0 { return "Today's limit of \(newPerDay) new cards is reached. Raise it in Settings, or practise from a notebook." }
            if today > 0 { return "You reviewed \(today) card\(today == 1 ? "" : "s") today. Lovely work." }
            return "Nothing is due. Add a few cards or write some notes."
        }
        let notebookCount = Set(due.compactMap { $0.deck?.id }).count
        let minutes = max(1, Int((Double(due.count) * 0.3).rounded(.up)))
        let books = notebookCount == 1 ? "1 notebook" : "\(notebookCount) notebooks"
        return "Across \(books). About \(minutes) min."
    }

    private var streakBadge: some View {
        VStack(spacing: 2) {
            Image(systemName: "flame.fill")
                .font(.title2)
                .foregroundStyle(streak > 0 ? scheme.gradeHard : scheme.softInk.opacity(0.4))
                .symbolEffect(.bounce, value: flameBump)
            Text("\(streak)").font(.system(.title3, design: .rounded).bold().monospacedDigit())
                .contentTransition(.numericText())
                .animation(.snappy, value: streak)
            Text(streak == 1 ? "day" : "days").font(.caption2).foregroundColor(scheme.softInk)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(minWidth: 64)
        .background(scheme.paper.opacity(0.8), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Study streak, \(streak) day\(streak == 1 ? "" : "s")")
    }

    // MARK: Stats
    private var statRow: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            stat("Notebooks", decks.count, "books.vertical.fill")
            stat("Documents", totalDocs, "doc.text.fill")
            stat("Flashcards", totalCards, "rectangle.stack.fill")
            stat("Mastered", mastered, "checkmark.seal.fill")
            statText("Retention · 30 days", StudyStats.retention(logs).map { "\(Int(($0 * 100).rounded()))%" } ?? "–", "brain.head.profile")
        }
    }

    private func statText(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).foregroundStyle(scheme.accent).font(.subheadline)
            Text(value).font(.system(.title2, design: .rounded).bold().monospacedDigit())
            Text(title).font(.caption).foregroundColor(scheme.softInk).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(scheme, radius: 16)
    }

    private func stat(_ title: String, _ value: Int, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).foregroundStyle(scheme.accent).font(.subheadline)
            Text("\(value)").font(.system(.title2, design: .rounded).bold().monospacedDigit())
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            Text(title).font(.caption).foregroundColor(scheme.softInk).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(scheme, radius: 16)
    }

    // MARK: Bar charts (this week, coming up)
    private func barCard(_ title: String, _ trailing: String, _ week: [(date: Date, count: Int)]) -> some View {
        let peak = max(week.map { $0.count }.max() ?? 0, 1)
        let barHeight: CGFloat = 84
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(trailing).font(.caption).foregroundColor(scheme.softInk)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(week.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 6) {
                        Text(day.count > 0 ? "\(day.count)" : " ")
                            .font(.caption2.monospacedDigit()).foregroundColor(scheme.softInk)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(scheme.tint.opacity(0.7)).frame(height: barHeight)
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Calendar.current.isDateInToday(day.date) ? scheme.accent : scheme.accent.opacity(0.65))
                                .frame(height: (day.count == 0 || !barsIn) ? 0 : max(8, barHeight * CGFloat(day.count) / CGFloat(peak)))
                                .animation(.spring(response: 0.6, dampingFraction: 0.78).delay(Double(index) * 0.05), value: barsIn)
                        }
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(Calendar.current.isDateInToday(day.date) ? .bold : .regular))
                            .foregroundColor(Calendar.current.isDateInToday(day.date) ? scheme.ink : scheme.softInk)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide))): \(day.count) cards")
                }
            }
        }
        .padding(18)
        .surface(scheme, radius: 20)
    }

    // MARK: Notebooks grid
    private var notebooks: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Your notebooks").font(.headline)
                Spacer()
                Button(action: onNew) { Label("New", systemImage: "plus") }
                    .buttonStyle(.plain).foregroundStyle(scheme.accent).font(.subheadline.weight(.semibold))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                ForEach(decks) { deck in
                    Button { onOpen(deck) } label: { notebookCard(deck) }
                        .buttonStyle(PressableStyle())
                        .hoverLift()
                        .scrollTransition(.animated(.snappy)) { content, phase in
                            content
                                .opacity(phase.isIdentity ? 1 : 0.4)
                                .scaleEffect(phase.isIdentity ? 1 : 0.95)
                        }
                }
            }
        }
    }

    private func notebookCard(_ deck: Deck) -> some View {
        let cards = deck.allCards
        let newCount = cards.filter { $0.mastery == .new }.count
        let learning = cards.filter { $0.mastery == .learning }.count
        let done = cards.filter { $0.mastery == .mastered }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                DeckBadge(deck: deck, size: 36)
                Spacer()
                let dueHere = StudyQueue.build(cards, logs: logs, newLimit: newPerDay).count
                if dueHere > 0 { CountPill(count: dueHere, color: deck.color(scheme)) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(deck.title).font(.system(.headline, design: .serif)).foregroundColor(scheme.ink).lineLimit(1)
                Text(deck.summary).font(.caption).foregroundColor(scheme.softInk).lineLimit(1)
            }
            if !cards.isEmpty { MasteryBar(new: newCount, learning: learning, mastered: done, height: 6) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(scheme, radius: 18)
    }
}
