import SwiftUI

struct RootView: View {
  @Environment(AppNavigation.self) private var navigation
  @Environment(\.scenePhase) private var scenePhase
  @State private var showSettings = false

  var body: some View {
    @Bindable var navigation = navigation
    TabView(selection: $navigation.selection) {
      ComingSoonView(
        title: "Road to 1500", systemImage: "chart.line.uptrend.xyaxis",
        message: "Your dashboard arrives in milestone 5.", showSettings: $showSettings
      )
      .tabItem { Label("Home", systemImage: "house") }
      .tag(AppNavigation.Tab.home)

      GamesView(showSettings: $showSettings)
        .tabItem { Label("Games", systemImage: "list.bullet.rectangle") }
        .tag(AppNavigation.Tab.games)

      ComingSoonView(
        title: "Openings", systemImage: "book",
        message: "Your opening repertoire arrives in milestone 3.", showSettings: $showSettings
      )
      .tabItem { Label("Openings", systemImage: "book") }
      .tag(AppNavigation.Tab.openings)

      ComingSoonView(
        title: "Bots", systemImage: "person.2",
        message: "Bots arrive in milestone 4.", showSettings: $showSettings
      )
      .tabItem { Label("Bots", systemImage: "person.2") }
      .tag(AppNavigation.Tab.bots)

      AnalysisView(showSettings: $showSettings)
        .tabItem { Label("Analysis", systemImage: "magnifyingglass") }
        .tag(AppNavigation.Tab.analysis)
    }
    .sheet(isPresented: $showSettings) {
      SettingsView()
    }
    // iOS suspends the app in the background; start the next position fresh when back.
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        GameAnalyzer.shared.release("background")
      } else {
        GameAnalyzer.shared.hold("background")
      }
    }
  }
}

/// Placeholder for features of later milestones.
struct ComingSoonView: View {
  let title: LocalizedStringKey
  let systemImage: String
  let message: LocalizedStringKey
  @Binding var showSettings: Bool

  var body: some View {
    NavigationStack {
      ContentUnavailableView {
        Label(title, systemImage: systemImage)
      } description: {
        Text(message)
      }
      .navigationTitle(title)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            showSettings = true
          } label: {
            Label("Settings", systemImage: "gearshape")
          }
        }
      }
    }
  }
}
