import SwiftUI
import SwiftData

@main
struct SimplApp: App {
    @AppStorage("appTheme") private var appTheme = 0   // 0 system, 1 light, 2 dark
    @Environment(\.scenePhase) private var scenePhase

    let container: ModelContainer = SimplApp.makeContainer()

    /// Opens the on-device library. If an update can't read the old library, it is kept as a
    /// "-backup" file next to the original (never deleted) and a fresh library is started.
    static func makeContainer() -> ModelContainer {
        let schema = Schema([Deck.self, Flashcard.self, NoteDocument.self, ReviewLog.self])
        let config = ModelConfiguration(schema: schema)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            let base = config.url
            let stamp = Int(Date().timeIntervalSince1970)
            for ext in ["", "-wal", "-shm"] {
                let source = URL(fileURLWithPath: base.path + ext)
                let backup = URL(fileURLWithPath: base.deletingPathExtension().path + "-backup-\(stamp).store" + ext)
                try? FileManager.default.moveItem(at: source, to: backup)
            }
            do { return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)]) }
            catch { fatalError("Simpl couldn't open its library: \(error.localizedDescription)") }
        }
    }

    var body: some Scene {
        WindowGroup {
            MainContentView()
                .preferredColorScheme(appTheme == 1 ? .light : appTheme == 2 ? .dark : nil)
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active { try? container.mainContext.save() }   // always write to disk when leaving the app
                }
                #if os(macOS)
                .frame(minWidth: 820, minHeight: 560)
                #endif
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1080, height: 720)
        #endif
    }
}
