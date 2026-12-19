import SwiftData
import SwiftUI

@main
struct ProjectChessApp: App {
  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue
  @State private var navigation = AppNavigation()
  @State private var openings = OpeningStore()
  private let container: ModelContainer

  init() {
    AppSettings.registerDefaults()
    do {
      container = try ModelContainer(for: StoredGame.self)
    } catch {
      // Should never happen; keep the app usable without saved games.
      container = try! ModelContainer(
        for: StoredGame.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }
    GameAnalyzer.shared.modelContext = container.mainContext
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(navigation)
        .environment(openings)
        .environment(\.locale, Locale(identifier: language))
        .onAppear { AppLanguage.apply(language) }
        .onChange(of: language) { _, newValue in AppLanguage.apply(newValue) }
    }
    .modelContainer(container)
  }
}
