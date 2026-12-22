import AppIntents

/// "Find a couch in Scrounger", from Siri, Spotlight or Shortcuts.
struct SearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Search listings"
    static let description = IntentDescription("Opens Scrounger with a search near your city.")
    static let openAppWhenRun = true
    @Parameter(title: "What to look for") var what: String

    @MainActor func perform() async throws -> some IntentResult {
        Asked.shared.query = what
        return .result()
    }
}

struct ScroungerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SearchIntent(), phrases: ["Search \(.applicationName)", "Find something in \(.applicationName)"], shortTitle: "Search listings", systemImageName: "magnifyingglass")
    }
}

/// A search asked for from outside the app, picked up by the browse page.
@MainActor final class Asked: ObservableObject {
    static let shared = Asked()
    @Published var query: String?
}
