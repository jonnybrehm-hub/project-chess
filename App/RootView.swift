import SwiftUI

struct RootView: View {
  enum Tab: Hashable { case home, games, openings, bots, analysis }

  @State private var selection: Tab = .analysis
  @State private var showSettings = false

  var body: some View {
    TabView(selection: $selection) {
      ComingSoonView(
        title: "Road to 1500", systemImage: "chart.line.uptrend.xyaxis",
        message: "Your dashboard arrives in milestone 5.", showSettings: $showSettings
      )
      .tabItem { Label("Home", systemImage: "house") }
      .tag(Tab.home)

      ComingSoonView(
        title: "Games", systemImage: "list.bullet.rectangle",
        message: "Game import and analysis arrive in milestone 2.", showSettings: $showSettings
      )
      .tabItem { Label("Games", systemImage: "list.bullet.rectangle") }
      .tag(Tab.games)

      ComingSoonView(
        title: "Openings", systemImage: "book",
        message: "Your opening repertoire arrives in milestone 3.", showSettings: $showSettings
      )
      .tabItem { Label("Openings", systemImage: "book") }
      .tag(Tab.openings)

      ComingSoonView(
        title: "Bots", systemImage: "person.2",
        message: "Bots arrive in milestone 4.", showSettings: $showSettings
      )
      .tabItem { Label("Bots", systemImage: "person.2") }
      .tag(Tab.bots)

      AnalysisView(showSettings: $showSettings)
        .tabItem { Label("Analysis", systemImage: "magnifyingglass") }
        .tag(Tab.analysis)
    }
    .sheet(isPresented: $showSettings) {
      SettingsView()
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
