import SwiftUI
import SwiftData

// MARK: - Palette (one place instead of copies in every file)
extension ColorScheme {
    var ink: Color { self == .dark ? Color(red: 0.94, green: 0.92, blue: 0.90) : Color(red: 0.24, green: 0.18, blue: 0.15) }
    var softInk: Color { self == .dark ? Color(red: 0.75, green: 0.70, blue: 0.66) : Color(red: 0.45, green: 0.38, blue: 0.35) }
    var accent: Color { self == .dark ? Color(red: 0.52, green: 0.65, blue: 0.48) : Color(red: 0.41, green: 0.52, blue: 0.38) }
    var tint: Color { self == .dark ? Color(red: 0.20, green: 0.24, blue: 0.18) : Color(red: 0.88, green: 0.92, blue: 0.85) }
    var canvas: Color { self == .dark ? Color(red: 0.11, green: 0.10, blue: 0.09) : Color(red: 0.95, green: 0.94, blue: 0.91) }
    var paper: Color { self == .dark ? Color(red: 0.16, green: 0.15, blue: 0.14) : Color(red: 1.0, green: 0.995, blue: 0.98) }
    var onAccent: Color { self == .dark ? Color(red: 0.11, green: 0.10, blue: 0.09) : .white }

    /// Thin border used around cards and panels.
    var hairline: Color { self == .dark ? Color.white.opacity(0.09) : Color(red: 0.24, green: 0.18, blue: 0.15).opacity(0.10) }

    // Review grade colours
    var gradeForgot: Color { self == .dark ? Color(red: 0.90, green: 0.52, blue: 0.47) : Color(red: 0.78, green: 0.33, blue: 0.30) }
    var gradeHard: Color { self == .dark ? Color(red: 0.92, green: 0.70, blue: 0.40) : Color(red: 0.82, green: 0.53, blue: 0.22) }
    var gradeGood: Color { accent }
    var gradeEasy: Color { self == .dark ? Color(red: 0.50, green: 0.70, blue: 0.88) : Color(red: 0.29, green: 0.50, blue: 0.70) }
}

/// Colours a notebook can be tagged with.
enum DeckPalette {
    static let names = ["Sage", "Ocean", "Plum", "Clay", "Honey", "Slate"]
    private static let light: [Color] = [
        Color(red: 0.41, green: 0.52, blue: 0.38),
        Color(red: 0.25, green: 0.49, blue: 0.64),
        Color(red: 0.52, green: 0.36, blue: 0.58),
        Color(red: 0.74, green: 0.42, blue: 0.31),
        Color(red: 0.76, green: 0.55, blue: 0.16),
        Color(red: 0.40, green: 0.45, blue: 0.52)
    ]
    private static let dark: [Color] = [
        Color(red: 0.52, green: 0.65, blue: 0.48),
        Color(red: 0.44, green: 0.68, blue: 0.84),
        Color(red: 0.72, green: 0.56, blue: 0.78),
        Color(red: 0.90, green: 0.60, blue: 0.48),
        Color(red: 0.91, green: 0.74, blue: 0.38),
        Color(red: 0.62, green: 0.68, blue: 0.76)
    ]
    static var count: Int { names.count }
    static func color(_ index: Int, _ scheme: ColorScheme) -> Color {
        let list = scheme == .dark ? dark : light
        return list[((index % list.count) + list.count) % list.count]
    }
}

// MARK: - Models
@Model
final class Deck {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    /// "Notes" (documents only), "Flashcards" (cards only) or "Both"
    var workspaceType: String
    var colorIndex: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \Flashcard.deck) var cards: [Flashcard]?
    @Relationship(deleteRule: .cascade, inverse: \NoteDocument.deck) var notes: [NoteDocument]?

    init(title: String, workspaceType: String = "Both", colorIndex: Int = 0) {
        self.id = UUID()
        self.title = title
        self.createdAt = Date()
        self.workspaceType = workspaceType
        self.colorIndex = colorIndex
        self.cards = []
        self.notes = []
    }

    func color(_ scheme: ColorScheme) -> Color { DeckPalette.color(colorIndex, scheme) }

    var symbol: String {
        switch workspaceType {
        case "Notes": return "doc.text.fill"
        case "Flashcards": return "rectangle.stack.fill"
        default: return "books.vertical.fill"
        }
    }

    var allCards: [Flashcard] { cards ?? [] }
    var dueCards: [Flashcard] { allCards.filter { $0.isDue }.sorted { $0.dueDate < $1.dueDate } }
    var dueCount: Int { allCards.filter { $0.isDue }.count }
    var masteredCount: Int { allCards.filter { $0.mastery == .mastered }.count }

    var summary: String {
        let n = notes?.count ?? 0, c = cards?.count ?? 0
        switch workspaceType {
        case "Notes": return "\(n) document\(n == 1 ? "" : "s")"
        case "Flashcards": return "\(c) card\(c == 1 ? "" : "s")"
        default: return "\(n) document\(n == 1 ? "" : "s") · \(c) card\(c == 1 ? "" : "s")"
        }
    }
}

@Model
final class NoteDocument {
    @Attribute(.unique) var id: UUID
    var title: String
    var body: String
    var createdAt: Date
    var modifiedAt: Date
    var fontSize: Double
    /// Rich text (RTF) with fonts, sizes, colours and alignment. `body` keeps a plain-text copy for search and counts.
    @Attribute(.externalStorage) var richData: Data?
    var deck: Deck?

    init(title: String = "") {
        self.id = UUID()
        self.title = title
        self.body = ""
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.fontSize = 17
    }

    var displayTitle: String { title.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled document" : title }
    var wordCount: Int { body.split(whereSeparator: { $0.isWhitespace }).count }
}

enum Mastery { case new, learning, mastered }

/// The outcome of grading a card (used for previews on the grade buttons).
struct FlashcardSchedule {
    var stability: Double
    var difficulty: Double
    var days: Int
    var state: Int
}

/// A card's scheduling state, kept so a grade can be undone.
struct FlashcardSnapshot {
    let stability: Double, difficulty: Double
    let repetitions: Int, lapses: Int, state: Int
    let dueDate: Date
    let lastReviewed: Date?
}

@Model
final class Flashcard {
    @Attribute(.unique) var id: UUID
    var front: String
    var back: String
    var createdAt: Date
    var dueDate: Date
    var stability: Double
    var difficulty: Double
    var repetitions: Int
    var lapses: Int
    var state: Int          // 0 new, 1 relearning, 2 review
    var isStarred: Bool = false
    var lastReviewed: Date?
    var deck: Deck?

    init(front: String, back: String) {
        self.id = UUID()
        self.front = front
        self.back = back
        self.createdAt = Date()
        self.dueDate = Date()
        self.stability = 0
        self.difficulty = 0
        self.repetitions = 0
        self.lapses = 0
        self.state = 0
    }

    var isDue: Bool { dueDate <= Date() }

    var mastery: Mastery {
        if state == 0 { return .new }
        return stability >= 21 ? .mastered : .learning
    }

    // MARK: Scheduling (FSRS-4.5 memory model)

    /// What would happen for each grade if the card were answered now, indexed by rating - 1.
    func projections(now: Date = Date()) -> [FlashcardSchedule] {
        var out: [FlashcardSchedule] = []
        if state == 0 || stability <= 0 || difficulty <= 0 {
            for g in 1...4 {
                let s0 = FSRS.initialStability(g)
                out.append(FlashcardSchedule(stability: s0, difficulty: FSRS.initialDifficulty(g),
                                             days: g == 1 ? 0 : FSRS.days(forStability: s0),
                                             state: g == 1 ? 1 : 2))
            }
        } else {
            let elapsed = lastReviewed.map { max(0, now.timeIntervalSince($0) / 86_400) } ?? stability
            let r = FSRS.retrievability(elapsed: elapsed, stability: stability)
            for g in 1...4 {
                let d = FSRS.nextDifficulty(difficulty, g)
                if g == 1 {
                    out.append(FlashcardSchedule(stability: FSRS.lapseStability(d: difficulty, s: stability, r: r),
                                                 difficulty: d, days: 0, state: 1))
                } else {
                    let s1 = FSRS.recallStability(d: difficulty, s: stability, r: r, grade: g)
                    out.append(FlashcardSchedule(stability: s1, difficulty: d, days: FSRS.days(forStability: s1), state: 2))
                }
            }
        }
        // Keep Hard < Good < Easy even when rounding would make them equal.
        out[1].days = min(out[1].days, out[2].days)
        out[2].days = max(out[2].days, out[1].days + 1)
        out[3].days = max(out[3].days, out[2].days + 1)
        return out
    }

    /// rating: 1 Forgot, 2 Hard, 3 Good, 4 Easy
    func projected(_ rating: Int, now: Date = Date()) -> FlashcardSchedule {
        projections(now: now)[min(4, max(1, rating)) - 1]
    }

    /// Cards come back at the start of their due day, so a morning session never misses them.
    static func dueDate(afterDays days: Int, from now: Date) -> Date {
        guard days > 0 else { return now }
        let calendar = Calendar.current
        let target = calendar.date(byAdding: .day, value: days, to: now) ?? now
        return calendar.startOfDay(for: target)
    }

    func grade(_ rating: Int, now: Date = Date()) {
        let s = projected(rating, now: now)
        repetitions += 1
        if rating <= 1 { lapses += 1 }
        stability = s.stability
        difficulty = s.difficulty
        state = s.state
        lastReviewed = now
        dueDate = Flashcard.dueDate(afterDays: s.days, from: now)
    }

    // MARK: Cloze and leeches

    /// A card written like "The capital is {{c1::Canberra}}" becomes a fill-in-the-blank.
    var isCloze: Bool { Cloze.contains(front) }
    /// What the front of the card shows during review.
    var promptText: String { isCloze ? Cloze.masked(front) : front }
    /// What the back of the card shows during review.
    var answerText: String {
        guard isCloze else { return back }
        let full = Cloze.revealed(front)
        return back.isEmpty ? full : full + "\n\n" + back
    }
    /// A card forgotten many times; worth rewriting or splitting up.
    var isLeech: Bool { lapses >= 8 }

    /// Short label such as "soon", "3 days" or "2 mo" for the grade buttons.
    func intervalLabel(for rating: Int) -> String {
        let days = projected(rating).days
        switch days {
        case 0: return "soon"
        case 1: return "1 day"
        case 2..<30: return "\(days) days"
        case 30..<365: return "\(Int((Double(days) / 30).rounded())) mo"
        default:
            let years = Double(days) / 365
            return String(format: "%.1f yr", years)
        }
    }

    func resetProgress() {
        stability = 0; difficulty = 0; repetitions = 0; lapses = 0; state = 0
        dueDate = Date(); lastReviewed = nil
    }

    // MARK: Undo support
    func snapshot() -> FlashcardSnapshot {
        FlashcardSnapshot(stability: stability, difficulty: difficulty, repetitions: repetitions,
                 lapses: lapses, state: state, dueDate: dueDate, lastReviewed: lastReviewed)
    }

    func restore(_ s: FlashcardSnapshot) {
        stability = s.stability; difficulty = s.difficulty
        repetitions = s.repetitions; lapses = s.lapses; state = s.state
        dueDate = s.dueDate; lastReviewed = s.lastReviewed
    }
}

/// One row per answered card, used for streaks, charts, retention and the daily new-card limit.
@Model
final class ReviewLog {
    var id: UUID = UUID()
    var date: Date = Date()
    var rating: Int = 3
    var cardID: UUID? = nil
    var deckID: UUID? = nil
    /// True when this answer was the first time the card was ever studied.
    var wasNew: Bool = false

    init(rating: Int, cardID: UUID? = nil, deckID: UUID? = nil, wasNew: Bool = false) {
        self.id = UUID()
        self.date = Date()
        self.rating = rating
        self.cardID = cardID
        self.deckID = deckID
        self.wasNew = wasNew
    }
}

// MARK: - Spaced-repetition maths (FSRS-4.5 default parameters)
enum FSRS {
    private static let w: [Double] = [0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474,
                                      0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755]
    private static let decay = -0.5
    private static let factor = 19.0 / 81.0

    /// The share of cards you want to still remember when they come back (set in Settings).
    static var desiredRetention: Double {
        let v = UserDefaults.standard.double(forKey: "desiredRetention")
        return v == 0 ? 0.9 : min(0.97, max(0.7, v))
    }

    /// Chance of recalling a card `elapsed` days after its last review.
    static func retrievability(elapsed: Double, stability: Double) -> Double {
        guard stability > 0 else { return 0 }
        return pow(1 + factor * max(0, elapsed) / stability, decay)
    }

    static func days(forStability s: Double) -> Int {
        let interval = s / factor * (pow(desiredRetention, 1 / decay) - 1)
        return max(1, min(36_500, Int(interval.rounded())))
    }

    static func initialStability(_ grade: Int) -> Double { max(0.1, w[min(4, max(1, grade)) - 1]) }

    static func initialDifficulty(_ grade: Int) -> Double { clamp(w[4] - w[5] * Double(grade - 3)) }

    static func nextDifficulty(_ d: Double, _ grade: Int) -> Double {
        let moved = d - w[6] * Double(grade - 3)
        return clamp(w[7] * w[4] + (1 - w[7]) * moved)
    }

    static func recallStability(d: Double, s: Double, r: Double, grade: Int) -> Double {
        let hardPenalty = grade == 2 ? w[15] : 1
        let easyBonus = grade == 4 ? w[16] : 1
        let growth = exp(w[8]) * (11 - d) * pow(s, -w[9]) * (exp((1 - r) * w[10]) - 1) * hardPenalty * easyBonus
        return max(0.1, s * (1 + growth))
    }

    static func lapseStability(d: Double, s: Double, r: Double) -> Double {
        let v = w[11] * pow(d, -w[12]) * (pow(s + 1, w[13]) - 1) * exp((1 - r) * w[14])
        return max(0.1, min(v, s))
    }

    private static func clamp(_ d: Double) -> Double { min(10, max(1, d)) }
}

// MARK: - Cloze (fill-in-the-blank) cards
enum Cloze {
    private static let regex = try? NSRegularExpression(pattern: "\\{\\{c\\d+::(.*?)(?:::(.*?))?\\}\\}",
                                                        options: [.dotMatchesLineSeparators])

    static func contains(_ text: String) -> Bool {
        guard text.contains("{{"), let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// "The capital is [...]"
    static func masked(_ text: String) -> String {
        replace(text) { _, hint in hint.map { "[\($0)]" } ?? "[…]" }
    }

    /// "The capital is Canberra"
    static func revealed(_ text: String) -> String {
        replace(text) { answer, _ in answer }
    }

    private static func replace(_ text: String, _ transform: (String, String?) -> String) -> String {
        guard let regex else { return text }
        let source = text as NSString
        var result = text
        for m in regex.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            let answer = source.substring(with: m.range(at: 1))
            let hint = m.range(at: 2).location != NSNotFound ? source.substring(with: m.range(at: 2)) : nil
            result = (result as NSString).replacingCharacters(in: m.range, with: transform(answer, hint))
        }
        return result
    }
}

// MARK: - Today's study queue
enum StudyQueue {
    /// Cards due now, with brand-new cards limited to what's left of today's new-card allowance.
    static func build(_ cards: [Flashcard], logs: [ReviewLog], newLimit: Int) -> [Flashcard] {
        let now = Date()
        let calendar = Calendar.current
        let introduced = logs.filter { $0.wasNew && calendar.isDateInToday($0.date) }.count
        var allowance = max(0, newLimit - introduced)
        let due = cards.filter { $0.dueDate <= now }.sorted { $0.dueDate < $1.dueDate }
        return due.filter { card in
            if card.state != 0 { return true }
            if allowance > 0 { allowance -= 1; return true }
            return false
        }
    }
}

// MARK: - Study statistics
enum StudyStats {
    /// Consecutive days with at least one review. A streak stays alive until the end of the next day.
    static func streak(_ logs: [ReviewLog]) -> Int {
        let calendar = Calendar.current
        let days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: Date())
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while days.contains(day) && count < 5000 {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    static func today(_ logs: [ReviewLog]) -> Int {
        let calendar = Calendar.current
        return logs.filter { calendar.isDateInToday($0.date) }.count
    }

    /// Share of answers in the last `days` days that weren't "Forgot". Needs a few answers to mean anything.
    static func retention(_ logs: [ReviewLog], days: Int = 30) -> Double? {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let recent = logs.filter { $0.date >= cutoff }
        guard recent.count >= 5 else { return nil }
        return Double(recent.filter { $0.rating > 1 }.count) / Double(recent.count)
    }

    /// How many cards come due on each of the next `n` days (today includes anything overdue).
    static func forecast(_ cards: [Flashcard], days n: Int) -> [(date: Date, count: Int)] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        var buckets = [Int](repeating: 0, count: n)
        for card in cards where card.state != 0 {
            let day = calendar.startOfDay(for: card.dueDate)
            let offset = max(0, calendar.dateComponents([.day], from: start, to: day).day ?? 0)
            if offset < n { buckets[offset] += 1 }
        }
        return (0..<n).map { (date: calendar.date(byAdding: .day, value: $0, to: start) ?? start, count: buckets[$0]) }
    }

    /// Review counts for the last `n` days, oldest first.
    static func lastDays(_ n: Int, logs: [ReviewLog]) -> [(date: Date, count: Int)] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        var buckets: [Date: Int] = [:]
        for log in logs { buckets[calendar.startOfDay(for: log.date), default: 0] += 1 }
        var result: [(date: Date, count: Int)] = []
        for offset in stride(from: n - 1, through: 0, by: -1) {
            let day = calendar.date(byAdding: .day, value: -offset, to: start) ?? start
            result.append((date: day, count: buckets[day] ?? 0))
        }
        return result
    }
}

// MARK: - Text import / export for flashcards
enum CardParser {
    /// Reads lines like "Question :: Answer" (a tab or " | " also work).
    static func parse(_ text: String) -> [(front: String, back: String)] {
        var out: [(front: String, back: String)] = []
        for raw in text.split(whereSeparator: { $0.isNewline }) {
            var line = String(raw).trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "* ", "• "] where line.hasPrefix(bullet) { line = String(line.dropFirst(bullet.count)); break }
            if Cloze.contains(line) { out.append((front: line, back: "")); continue }
            for separator in ["::", "\t", " | "] {
                if let range = line.range(of: separator) {
                    let front = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                    let back = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                    if !front.isEmpty && !back.isEmpty { out.append((front: front, back: back)) }
                    break
                }
            }
        }
        return out
    }

    static func export(_ cards: [Flashcard]) -> String {
        cards.map { card -> String in
            let front = card.front.replacingOccurrences(of: "\n", with: " ")
            if card.isCloze { return front }
            return "\(front) :: \(card.back.replacingOccurrences(of: "\n", with: " "))"
        }
        .joined(separator: "\n")
    }
}
