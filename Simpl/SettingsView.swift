import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Settings
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme

    @Query private var decks: [Deck]
    @Query private var logs: [ReviewLog]

    @AppStorage("appTheme") private var appTheme = 0
    @AppStorage("newPerDay") private var newPerDay = 20
    @AppStorage("dailyGoal") private var dailyGoal = 20
    @AppStorage("desiredRetention") private var retention = 0.9
    @AppStorage("reminderOn") private var reminderOn = false
    @AppStorage("reminderMinutes") private var reminderMinutes = 19 * 60

    @State private var exporting = false
    @State private var importing = false
    @State private var backup = BackupDocument(data: Data())
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appTheme) {
                        Text("Match system").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }
                }

                Section {
                    Stepper("New cards per day: \(newPerDay)", value: $newPerDay, in: 0...200, step: 5)
                    Stepper("Daily goal: \(dailyGoal == 0 ? "off" : "\(dailyGoal) reviews")", value: $dailyGoal, in: 0...300, step: 5)
                    Picker("Target retention", selection: $retention) {
                        Text("80%").tag(0.8)
                        Text("85%").tag(0.85)
                        Text("90%").tag(0.9)
                        Text("95%").tag(0.95)
                    }
                } header: {
                    Text("Studying")
                } footer: {
                    Text("Simpl schedules reviews with the FSRS memory model. Higher retention means cards come back sooner and you remember more of them, at the cost of more reviews. 90% is a good balance. The new-card limit stops a big import from burying you on day one.")
                }

                Section {
                    Toggle("Daily reminder", isOn: $reminderOn)
                    if reminderOn {
                        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("A gentle nudge at the same time each day.")
                }

                Section {
                    Button { prepareExport() } label: { Label("Export backup…", systemImage: "square.and.arrow.up") }
                    Button { importing = true } label: { Label("Restore from backup…", systemImage: "square.and.arrow.down") }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("A backup holds every notebook, document, card and its review progress in one file. Restoring adds anything that's missing and never overwrites what's already here.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
            }
            .onChange(of: reminderOn) { _, on in applyReminder(on) }
            .onChange(of: reminderMinutes) { _, _ in if reminderOn { applyReminder(true) } }
            .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "Simpl Backup") { result in
                if case .failure(let error) = result { notice = "Couldn't save the backup: \(error.localizedDescription)" }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .alert("Simpl", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(notice ?? "") }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    // MARK: Reminder
    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                let start = Calendar.current.startOfDay(for: Date())
                return Calendar.current.date(byAdding: .minute, value: reminderMinutes, to: start) ?? start
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                reminderMinutes = (c.hour ?? 19) * 60 + (c.minute ?? 0)
            })
    }

    private func applyReminder(_ on: Bool) {
        guard on else { Reminders.cancel(); return }
        let minutes = reminderMinutes
        Task {
            let granted = await Reminders.schedule(hour: minutes / 60, minute: minutes % 60)
            if !granted {
                reminderOn = false
                notice = "Notifications are turned off for Simpl. Allow them in system Settings to get reminders."
            }
        }
    }

    // MARK: Backup
    private func prepareExport() {
        do {
            backup = BackupDocument(data: try LibraryBackup.make(decks: decks, logs: logs))
            exporting = true
        } catch {
            notice = "Couldn't prepare the backup: \(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            notice = "Couldn't open that file: \(error.localizedDescription)"
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let summary = try LibraryBackup.restore(data, into: modelContext, existingDecks: decks, existingLogs: logs)
                notice = summary
            } catch {
                notice = "That doesn't look like a Simpl backup."
            }
        }
    }
}

// MARK: - Daily reminder
enum Reminders {
    private static let identifier = "simpl.daily-review"

    /// Asks for permission if needed, then schedules a repeating daily notification. Returns false if not allowed.
    static func schedule(hour: Int, minute: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        let content = UNMutableNotificationContent()
        content.title = "Time to review"
        content.body = "A few minutes now keeps your cards fresh."
        content.sound = .default
        var when = DateComponents()
        when.hour = hour
        when.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return true
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}

// MARK: - Backup file
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct LibraryBackup: Codable {
    struct CardDTO: Codable {
        var id: UUID
        var front: String, back: String
        var createdAt: Date, dueDate: Date
        var stability: Double, difficulty: Double
        var repetitions: Int, lapses: Int, state: Int
        var isStarred: Bool
        var lastReviewed: Date?
    }
    struct NoteDTO: Codable {
        var id: UUID
        var title: String, body: String
        var createdAt: Date, modifiedAt: Date
        var fontSize: Double
        var richData: Data?
    }
    struct DeckDTO: Codable {
        var id: UUID
        var title: String
        var createdAt: Date
        var workspaceType: String
        var colorIndex: Int
        var cards: [CardDTO]
        var notes: [NoteDTO]
    }
    struct LogDTO: Codable {
        var id: UUID
        var date: Date
        var rating: Int
        var cardID: UUID?, deckID: UUID?
        var wasNew: Bool
    }

    var format = "simpl-backup"
    var version = 1
    var exportedAt = Date()
    var decks: [DeckDTO]
    var logs: [LogDTO]

    static func make(decks: [Deck], logs: [ReviewLog]) throws -> Data {
        let backup = LibraryBackup(
            decks: decks.map { deck in
                DeckDTO(id: deck.id, title: deck.title, createdAt: deck.createdAt, workspaceType: deck.workspaceType,
                        colorIndex: deck.colorIndex,
                        cards: deck.allCards.map { c in
                            CardDTO(id: c.id, front: c.front, back: c.back, createdAt: c.createdAt, dueDate: c.dueDate,
                                    stability: c.stability, difficulty: c.difficulty, repetitions: c.repetitions,
                                    lapses: c.lapses, state: c.state, isStarred: c.isStarred, lastReviewed: c.lastReviewed)
                        },
                        notes: (deck.notes ?? []).map { n in
                            NoteDTO(id: n.id, title: n.title, body: n.body, createdAt: n.createdAt, modifiedAt: n.modifiedAt,
                                    fontSize: n.fontSize, richData: n.richData)
                        })
            },
            logs: logs.map { LogDTO(id: $0.id, date: $0.date, rating: $0.rating, cardID: $0.cardID, deckID: $0.deckID, wasNew: $0.wasNew) })
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    /// Adds notebooks and review history that aren't in the library yet. Existing items are left alone.
    static func restore(_ data: Data, into context: ModelContext, existingDecks: [Deck], existingLogs: [ReviewLog]) throws -> String {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(LibraryBackup.self, from: data)
        guard backup.format == "simpl-backup" else { throw CocoaError(.fileReadCorruptFile) }

        let knownDecks = Set(existingDecks.map { $0.id })
        var addedDecks = 0, addedCards = 0, addedNotes = 0
        for dto in backup.decks where !knownDecks.contains(dto.id) {
            let deck = Deck(title: dto.title, workspaceType: dto.workspaceType, colorIndex: dto.colorIndex)
            deck.id = dto.id
            deck.createdAt = dto.createdAt
            context.insert(deck)
            for c in dto.cards {
                let card = Flashcard(front: c.front, back: c.back)
                card.id = c.id
                card.createdAt = c.createdAt
                card.dueDate = c.dueDate
                card.stability = c.stability
                card.difficulty = c.difficulty
                card.repetitions = c.repetitions
                card.lapses = c.lapses
                card.state = c.state
                card.isStarred = c.isStarred
                card.lastReviewed = c.lastReviewed
                context.insert(card)
                card.deck = deck
                addedCards += 1
            }
            for n in dto.notes {
                let note = NoteDocument(title: n.title)
                note.id = n.id
                note.body = n.body
                note.createdAt = n.createdAt
                note.modifiedAt = n.modifiedAt
                note.fontSize = n.fontSize
                note.richData = n.richData
                context.insert(note)
                note.deck = deck
                addedNotes += 1
            }
            addedDecks += 1
        }

        let knownLogs = Set(existingLogs.map { $0.id })
        var addedLogs = 0
        for l in backup.logs where !knownLogs.contains(l.id) {
            let log = ReviewLog(rating: l.rating, cardID: l.cardID, deckID: l.deckID, wasNew: l.wasNew)
            log.id = l.id
            log.date = l.date
            context.insert(log)
            addedLogs += 1
        }
        try context.save()

        if addedDecks == 0 && addedLogs == 0 { return "Everything in that backup is already in your library." }
        return "Restored \(addedDecks) notebook\(addedDecks == 1 ? "" : "s") with \(addedNotes) document\(addedNotes == 1 ? "" : "s") and \(addedCards) card\(addedCards == 1 ? "" : "s"), plus \(addedLogs) review\(addedLogs == 1 ? "" : "s") of history."
    }
}
