import ChessCore
import SwiftData
import SwiftUI
import UIKit

/// Filters of the game list. Result and color are from the owner's point of view.
struct GameFilter: Equatable {
  var timeClass: TimeClass?
  var outcome: GameOutcome?
  var color: Side?
  var family: String?

  var isActive: Bool { timeClass != nil || outcome != nil || color != nil || family != nil }

  func matches(_ game: StoredGame, username: String, search: String) -> Bool {
    if let timeClass, game.timeClass != timeClass { return false }
    let side = game.userSide(username: username)
    if let color, side != color { return false }
    if let outcome {
      guard let side, game.outcome(for: side) == outcome else { return false }
    }
    if let family, game.opening?.family != family { return false }
    let query = search.trimmingCharacters(in: .whitespaces)
    if !query.isEmpty {
      let fields = [game.white, game.black, game.openingName ?? "", game.eco ?? ""]
      if !fields.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return false }
    }
    return true
  }
}

/// The owner's games: chess.com import, pasted PGN, filters and analysis status.
struct GamesView: View {
  @Binding var showSettings: Bool

  @Environment(\.modelContext) private var modelContext
  @Query private var storedGames: [StoredGame]
  @AppStorage(AppSettings.Key.chessComUsername) private var username = ""
  @AppStorage(AppSettings.Key.autoAnalyze) private var autoAnalyze = true

  @State private var importer = GameImporter()
  @State private var filter = GameFilter()
  @State private var search = ""
  @State private var showPaste = false
  @State private var usernameInput = ""
  @State private var didAutoRefresh = false

  private var analyzer: GameAnalyzer { GameAnalyzer.shared }
  private var games: [StoredGame] { storedGames.sorted { $0.date > $1.date } }

  var body: some View {
    NavigationStack {
      Group {
        if games.isEmpty {
          emptyState
        } else {
          list
        }
      }
      .navigationTitle("Games")
      .toolbar { toolbarContent }
      .sheet(isPresented: $showPaste) {
        PastePGNSheet { text in
          Task { await importPGN(text) }
        }
      }
    }
    .task { await autoRefresh() }
    .task(id: importer.status) {
      guard case .finished = importer.status else { return }
      do {
        try await Task.sleep(for: .seconds(4))
        importer.dismissStatus()
      } catch {}
    }
  }

  // MARK: - List

  private var list: some View {
    let all = games
    let filtered = all.filter { filter.matches($0, username: username, search: search) }
    return List {
      if importer.status != .idle || analyzer.currentID != nil || analyzer.engineUnavailable {
        Section {
          importBanner
          analysisBanner
        }
      }

      Section {
        filterBar(all)
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
      }

      retrySection(all)

      Section {
        ForEach(filtered) { game in
          NavigationLink {
            GameReviewView(game: game)
          } label: {
            GameRow(game: game, username: username)
          }
          .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
              delete(game)
            } label: {
              Label("Delete", systemImage: "trash")
            }
          }
          .swipeActions(edge: .leading) {
            if !game.isAnalyzed, !analyzer.isQueued(game.gameID) {
              Button {
                analyzer.enqueue([game.gameID], first: true)
              } label: {
                Label("Analyze", systemImage: "cpu")
              }
              .tint(.blue)
            }
          }
        }
        if !username.isEmpty, !filter.isActive, search.isEmpty {
          Button {
            Task { await loadOlder() }
          } label: {
            Label("Load older games", systemImage: "clock.arrow.circlepath")
          }
          .disabled(importer.isRunning)
        }
      } header: {
        Text("^[\(filtered.count) game](inflect: true)")
      }
    }
    .searchable(text: $search, prompt: Text("Opponent or opening"))
    .refreshable { await refresh() }
  }

  @ViewBuilder
  private var importBanner: some View {
    switch importer.status {
    case .idle:
      EmptyView()
    case .running:
      HStack(spacing: 10) {
        ProgressView()
        Text("Loading games…")
      }
      .font(.subheadline)
    case .finished(let added):
      Label {
        if added == 0 {
          Text("No new games")
        } else {
          Text("^[\(added) new game](inflect: true)")
        }
      } icon: {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      }
      .font(.subheadline)
    case .failed(let error):
      HStack {
        Label {
          Text(message(for: error))
        } icon: {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        Spacer()
        Button {
          importer.dismissStatus()
        } label: {
          Image(systemName: "xmark")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Close")
      }
      .font(.subheadline)
    }
  }

  @ViewBuilder
  private var analysisBanner: some View {
    if analyzer.currentID != nil {
      VStack(alignment: .leading, spacing: 6) {
        Label {
          if analyzer.isPaused {
            Text("Analysis paused while the engine is in use")
          } else {
            Text("Analyzing games: \(analyzer.queue.count) left")
          }
        } icon: {
          Image(systemName: "cpu")
        }
        .font(.subheadline)
        ProgressView(value: analyzer.progress)
      }
    } else if analyzer.engineUnavailable {
      Label("Engine unavailable", systemImage: "exclamationmark.triangle")
        .font(.subheadline)
        .foregroundStyle(.orange)
    }
  }

  private func filterBar(_ all: [StoredGame]) -> some View {
    let families = Array(Set(all.compactMap { $0.opening?.family })).sorted()
    return ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        Menu {
          Picker("Time control", selection: $filter.timeClass) {
            Text("All").tag(TimeClass?.none)
            ForEach([TimeClass.bullet, .blitz, .rapid, .daily], id: \.self) { timeClass in
              Label(timeClass.title, systemImage: timeClass.symbolName).tag(Optional(timeClass))
            }
          }
        } label: {
          chip(filter.timeClass.map { Text($0.title) } ?? Text("Time control"), active: filter.timeClass != nil)
        }

        if !username.isEmpty {
          Menu {
            Picker("Result", selection: $filter.outcome) {
              Text("All").tag(GameOutcome?.none)
              Text("Wins").tag(Optional(GameOutcome.win))
              Text("Losses").tag(Optional(GameOutcome.loss))
              Text("Draws").tag(Optional(GameOutcome.draw))
            }
          } label: {
            chip(outcomeTitle, active: filter.outcome != nil)
          }

          Menu {
            Picker("Color", selection: $filter.color) {
              Text("All").tag(Side?.none)
              Text("White").tag(Optional(Side.white))
              Text("Black").tag(Optional(Side.black))
            }
          } label: {
            chip(colorTitle, active: filter.color != nil)
          }
        }

        if !families.isEmpty {
          Menu {
            Picker("Opening", selection: $filter.family) {
              Text("All").tag(String?.none)
              ForEach(families, id: \.self) { family in
                Text(verbatim: family).tag(Optional(family))
              }
            }
          } label: {
            chip(filter.family.map { Text(verbatim: $0) } ?? Text("Opening"), active: filter.family != nil)
          }
        }

        if filter.isActive {
          Button("Reset") { filter = GameFilter() }
            .font(.subheadline)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 4)
    }
  }

  private var outcomeTitle: Text {
    switch filter.outcome {
    case .win: Text("Wins")
    case .loss: Text("Losses")
    case .draw: Text("Draws")
    case nil: Text("Result")
    }
  }

  private var colorTitle: Text {
    switch filter.color {
    case .white: Text("White")
    case .black: Text("Black")
    case nil: Text("Color")
    }
  }

  private func chip(_ label: Text, active: Bool) -> some View {
    HStack(spacing: 4) {
      label.lineLimit(1)
      Image(systemName: "chevron.down")
        .font(.caption2)
    }
    .font(.subheadline)
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(Capsule().fill(active ? Color.accentColor.opacity(0.25) : Color(.secondarySystemBackground)))
    .foregroundStyle(active ? Color.accentColor : Color.primary)
  }

  @ViewBuilder
  private func retrySection(_ all: [StoredGame]) -> some View {
    let analyzed = all.filter { $0.isAnalyzed }
    let mistakes = analyzed.reduce(0) { (sum: Int, game: StoredGame) -> Int in
      if let side = game.userSide(username: username) { return sum + (game.mistakes(of: side) ?? 0) }
      return sum + (game.mistakesWhite ?? 0) + (game.mistakesBlack ?? 0)
    }
    if mistakes > 0 {
      Section {
        NavigationLink {
          RetryAllMistakesView(games: analyzed, username: username)
        } label: {
          Label {
            VStack(alignment: .leading, spacing: 2) {
              Text("Retry my mistakes")
                .font(.body.weight(.semibold))
              Text("^[\(mistakes) mistake](inflect: true) in ^[\(analyzed.count) analyzed game](inflect: true)")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          } icon: {
            Image(systemName: "arrow.counterclockwise.circle.fill")
              .foregroundStyle(MoveClass.mistake.color)
          }
        }
      }
    }
  }

  // MARK: - Empty state

  private var emptyState: some View {
    ScrollView {
      VStack(spacing: 18) {
        Image(systemName: "list.bullet.rectangle")
          .font(.system(size: 48))
          .foregroundStyle(.secondary)
        Text("Import your games")
          .font(.title2.weight(.semibold))
        Text("Enter your chess.com username. Your games are loaded from the public chess.com API and stay on this phone.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
        TextField("chess.com username", text: $usernameInput)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .textFieldStyle(.roundedBorder)
          .submitLabel(.go)
          .onSubmit { startImport() }
        Button {
          startImport()
        } label: {
          Label("Import games", systemImage: "arrow.down.circle")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(usernameInput.trimmingCharacters(in: .whitespaces).isEmpty || importer.isRunning)

        switch importer.status {
        case .running:
          ProgressView("Loading games from chess.com…")
        case .finished(let added) where added == 0:
          Text("No games found in the last three months.")
            .font(.subheadline)
            .foregroundStyle(.orange)
        case .failed(let error):
          Text(message(for: error))
            .font(.subheadline)
            .foregroundStyle(.orange)
            .multilineTextAlignment(.center)
        default:
          EmptyView()
        }

        Divider()
        Button {
          showPaste = true
        } label: {
          Label("Paste PGN", systemImage: "doc.on.clipboard")
        }
      }
      .padding(24)
    }
    .onAppear {
      if usernameInput.isEmpty { usernameInput = username }
    }
  }

  // MARK: - Toolbar

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Menu {
        Button {
          showPaste = true
        } label: {
          Label("Paste PGN", systemImage: "doc.on.clipboard")
        }
        if !username.isEmpty {
          Button {
            Task { await loadOlder() }
          } label: {
            Label("Load older games", systemImage: "clock.arrow.circlepath")
          }
          .disabled(importer.isRunning)
        }
        Button {
          analyzer.enqueue(games.filter { !$0.isAnalyzed }.map { $0.gameID })
        } label: {
          Label("Analyze all games", systemImage: "cpu")
        }
        .disabled(!games.contains { !$0.isAnalyzed })
      } label: {
        Image(systemName: "ellipsis.circle")
      }
    }
    ToolbarItemGroup(placement: .topBarTrailing) {
      if !username.isEmpty, !games.isEmpty {
        Button {
          Task { await refresh() }
        } label: {
          Label("Refresh", systemImage: "arrow.clockwise")
        }
        .disabled(importer.isRunning)
      }
      Button {
        showSettings = true
      } label: {
        Label("Settings", systemImage: "gearshape")
      }
    }
  }

  // MARK: - Actions

  private func message(for error: GameImporter.ImportError) -> LocalizedStringKey {
    switch error {
    case .invalidUsername: "That is not a valid chess.com username."
    case .userNotFound: "chess.com doesn't know this username."
    case .rateLimited: "chess.com is busy. Try again in a minute."
    case .network: "Couldn't reach chess.com. Check your internet connection."
    case .noGamesInPGN: "No games found in the text."
    }
  }

  private func startImport() {
    let name = usernameInput.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty, !importer.isRunning else { return }
    Task {
      let added = await importer.refresh(username: name, context: modelContext)
      if case .finished = importer.status { username = name }
      queueForAnalysis(added)
    }
  }

  private func refresh() async {
    let name = username.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return }
    queueForAnalysis(await importer.refresh(username: name, context: modelContext))
  }

  private func loadOlder() async {
    let name = username.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return }
    await importer.loadOlder(username: name, context: modelContext)
  }

  private func importPGN(_ text: String) async {
    queueForAnalysis(await importer.importPGN(text, context: modelContext))
  }

  /// New games are analysed automatically, newest first (at most 10 at once).
  private func queueForAnalysis(_ ids: [String]) {
    guard autoAnalyze, !ids.isEmpty else { return }
    analyzer.enqueue(Array(ids.prefix(10)))
  }

  /// Once per launch: fetch new games and analyse the newest unanalysed ones.
  private func autoRefresh() async {
    guard !didAutoRefresh else { return }
    didAutoRefresh = true
    if autoAnalyze {
      analyzer.enqueue(games.prefix(10).filter { !$0.isAnalyzed }.map { $0.gameID })
    }
    if !username.isEmpty, !games.isEmpty { await refresh() }
  }

  private func delete(_ game: StoredGame) {
    analyzer.remove(game.gameID)
    modelContext.delete(game)
    try? modelContext.save()
  }
}

/// One game in the list: result, opponent, opening, date and review summary.
struct GameRow: View {
  let game: StoredGame
  let username: String

  var body: some View {
    let side = game.userSide(username: username)
    HStack(spacing: 10) {
      ResultMark(outcome: side.flatMap { game.outcome(for: $0) }, result: game.result)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          if let side {
            Circle()
              .fill(side == .white ? Color(white: 0.95) : Color(white: 0.15))
              .overlay(Circle().stroke(Color.secondary, lineWidth: 0.5))
              .frame(width: 9, height: 9)
            Text(verbatim: game.name(of: side.opposite))
              .font(.body.weight(.semibold))
              .lineLimit(1)
            if let elo = game.elo(of: side.opposite) {
              Text(verbatim: "(\(elo))")
                .foregroundStyle(.secondary)
            }
          } else {
            Text(verbatim: "\(game.white) – \(game.black)")
              .font(.body.weight(.semibold))
              .lineLimit(1)
          }
        }
        if let opening = game.opening {
          Text(verbatim: "\(opening.eco) \(opening.name)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        HStack(spacing: 6) {
          Image(systemName: game.timeClass.symbolName)
          Text(game.date, format: .dateTime.day().month().year())
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
      }
      Spacer(minLength: 4)
      analysisInfo(side)
    }
  }

  @ViewBuilder
  private func analysisInfo(_ side: Side?) -> some View {
    let analyzer = GameAnalyzer.shared
    if game.isAnalyzed {
      if let side, let accuracy = game.accuracy(of: side) {
        VStack(alignment: .trailing, spacing: 3) {
          Text(verbatim: String(format: "%.1f", accuracy))
            .font(.subheadline.weight(.semibold).monospacedDigit())
          if let mistakes = game.mistakes(of: side), mistakes > 0 {
            HStack(spacing: 3) {
              ClassificationBadge(classification: .mistake, size: 13)
              Text(verbatim: "\(mistakes)")
                .font(.caption.monospacedDigit())
            }
          }
        }
      } else {
        VStack(alignment: .trailing, spacing: 2) {
          Text(verbatim: game.accuracyWhite.map { String(format: "%.1f", $0) } ?? "–")
          Text(verbatim: game.accuracyBlack.map { String(format: "%.1f", $0) } ?? "–")
        }
        .font(.caption.monospacedDigit())
      }
    } else if analyzer.currentID == game.gameID {
      Text(verbatim: "\(Int(analyzer.progress * 100)) %")
        .font(.caption.monospacedDigit())
        .foregroundStyle(Color.accentColor)
    } else if analyzer.isQueued(game.gameID) {
      Image(systemName: "clock")
        .foregroundStyle(.secondary)
    }
  }
}

/// Colored square with the result: + win, − loss, = draw (from the owner's side).
private struct ResultMark: View {
  let outcome: GameOutcome?
  let result: String

  var body: some View {
    RoundedRectangle(cornerRadius: 5)
      .fill(color)
      .frame(width: 26, height: 26)
      .overlay(
        Text(verbatim: symbol)
          .font(.system(size: outcome == nil ? 9 : 15, weight: .bold))
          .minimumScaleFactor(0.5)
          .foregroundStyle(.white)
      )
  }

  private var color: Color {
    switch outcome {
    case .win: Color(hex: 0x81B64C)
    case .loss: Color(hex: 0xFA412D)
    case .draw: Color(white: 0.55)
    case nil: Color(white: 0.4)
    }
  }

  private var symbol: String {
    switch outcome {
    case .win: "+"
    case .loss: "−"
    case .draw: "="
    case nil: result == "1/2-1/2" ? "½" : result
    }
  }
}

/// Sheet for pasting one or more games in PGN format.
struct PastePGNSheet: View {
  let onImport: (String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var text = ""

  var body: some View {
    NavigationStack {
      VStack(alignment: .leading, spacing: 10) {
        Text("Paste one or more games in PGN format.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
        TextEditor(text: $text)
          .font(.system(.footnote, design: .monospaced))
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .scrollContentBackground(.hidden)
          .padding(6)
          .background(RoundedRectangle(cornerRadius: 8).fill(Color(.secondarySystemBackground)))
        PasteButton(payloadType: String.self) { strings in
          if let first = strings.first { text = first }
        }
      }
      .padding()
      .navigationTitle("Paste PGN")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Import") {
            onImport(text)
            dismiss()
          }
          .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
  }
}
