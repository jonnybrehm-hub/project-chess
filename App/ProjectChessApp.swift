import SwiftUI

@main
struct ProjectChessApp: App {
  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue

  init() {
    AppSettings.registerDefaults()
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(\.locale, Locale(identifier: language))
        .onAppear { AppLanguage.apply(language) }
        .onChange(of: language) { _, newValue in AppLanguage.apply(newValue) }
    }
  }
}
