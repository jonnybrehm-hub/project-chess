import ChessCore
import SwiftUI
import UIKit

/// Full game review: board with best-move arrows and classification badges, eval bar and
/// graph, explanations per move, a summary at the start and "Retry mistakes".
struct GameReviewView: View {
  let game: StoredGame

  @Environment(AppNavigation.self) private var navigation
  @AppStorage(AppSettings.Key.chessComUsername) private var username = ""
  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue
  @AppStorage(AppSettings.Key.hapticsEnabled) private var hapticsEnabled = true

  @State private var model: ReviewModel?
  @State private var showReport = false

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }
  private var analyzer: GameAnalyzer { GameAnalyzer.shared }

  var body: some View {
    Group {
      if let model {
        content(model)
      } else {
        ProgressView()
      }
    }
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .toolbar { toolbarContent }
    .task {
      if model == nil {
        model = ReviewModel(game: game, userSide: game.userSide(username: username))
      }
      await model?.loadReport()
      if !game.isAnalyzed { analyzer.enqueue([game.gameID], first: true) }
    }
    .onChange(of: game.analyzedAt) {
      Task { await model?.loadReport() }
    }
    .sheet(isPresented: $showReport) {
      if let report = model?.report {
        ReportSheet(game: game, report: report)
      }
    }
    .sensoryFeedback(trigger: model?.index ?? 0) { _, _ in
      hapticsEnabled ? .selection : nil
    }
  }

  private var title: String {
    if let side = game.userSide(username: username) {
      return game.name(of: side.opposite)
    }
    return "\(game.white) – \(game.black)"
  }

  // MARK: - Layout

  @ViewBuilder
  private func content(_ model: ReviewModel) -> some View {
    let top = model.orientation.opposite
    let bottom = model.orientation
    VStack(spacing: 6) {
      player(top, model)
      HStack(spacing: 6) {
        EvalBar(score: model.whiteScore, orientation: model.orientation)
          .frame(width: 18)
        BoardView(
          position: model.line.currentPosition,
          orientation: model.orientation,
          lastMove: model.line.lastMove?.move,
          arrows: model.arrows,
          badge: model.badge,
          movableSides: []
        )
      }
      .padding(.horizontal, 8)
      player(bottom, model)

      if let report = model.report {
        EvalGraph(winChances: report.whiteWinChances, moves: report.moves, index: model.index) {
          model.go(to: $0)
        }
        .frame(height: 50)
        .padding(.horizontal, 8)
      }

      ScrollView {
        card(model)
          .padding(.horizontal, 8)
      }
      .scrollBounceBehavior(.basedOnSize)

      MoveListView(
        line: model.line, notation: notation,
        classifications: model.report?.moves.map(\.classification) ?? []
      ) { model.go(to: $0) }

      controls(model)
    }
    .padding(.top, 4)
  }

  private func player(_ side: Side, _ model: ReviewModel) -> some View {
    PlayerBar(
      name: game.name(of: side), elo: game.elo(of: side), side: side,
      accuracy: model.report?.accuracy(of: side), clock: model.clock(of: side))
  }

  @ViewBuilder
  private func card(_ model: ReviewModel) -> some View {
    if let review = model.currentReview {
      MoveCard(
        review: review, moveNumber: model.moveNumber(ply: review.ply), notation: notation,
        opening: review.classification == .book ? game.opening : nil)
    } else {
      summary(model)
    }
  }

  private func summary(_ model: ReviewModel) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      if let opening = game.opening {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "book.fill")
            .foregroundStyle(MoveClass.book.color)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(opening.eco) · \(opening.name)")
              .font(.subheadline.weight(.semibold))
            Text("Left book in move \(model.leftBookMoveNumber)")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }

      if let report = model.report {
        HStack(alignment: .top, spacing: 12) {
          SideSummary(name: game.white, side: .white, report: report)
          SideSummary(name: game.black, side: .black, report: report)
        }
        let userSide = game.userSide(username: username)
        let puzzles = model.puzzles(for: userSide)
        HStack {
          if !puzzles.isEmpty {
            NavigationLink {
              RetryMistakesView(puzzles: puzzles)
            } label: {
              Label("Retry mistakes (\(puzzles.count))", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.borderedProminent)
          }
          Button("Full report") { showReport = true }
            .buttonStyle(.bordered)
        }
        .font(.subheadline)
      } else {
        analysisStatus
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
  }

  @ViewBuilder
  private var analysisStatus: some View {
    if analyzer.currentID == game.gameID {
      VStack(alignment: .leading, spacing: 6) {
        Group {
          if analyzer.isPaused {
            Text("Analysis paused")
          } else {
            Text("Stockfish is analyzing the game…")
          }
        }
        .font(.subheadline)
        ProgressView(value: analyzer.progress)
      }
    } else if analyzer.isQueued(game.gameID) {
      Label("Waiting for analysis", systemImage: "clock")
        .font(.subheadline)
    } else if analyzer.engineUnavailable {
      Label("Engine unavailable", systemImage: "exclamationmark.triangle")
        .font(.subheadline)
        .foregroundStyle(.orange)
    } else {
      Button {
        analyzer.enqueue([game.gameID], first: true)
      } label: {
        Label("Analyze game", systemImage: "cpu")
      }
      .buttonStyle(.borderedProminent)
    }
  }

  private func controls(_ model: ReviewModel) -> some View {
    HStack {
      Button { model.flip() } label: { Image(systemName: "arrow.up.arrow.down") }
        .accessibilityLabel("Flip board")
      Spacer()
      Button { model.goToStart() } label: { Image(systemName: "backward.end.fill") }
        .disabled(!model.line.canGoBack)
        .accessibilityLabel("Start")
      Spacer()
      Button { model.goBack() } label: { Image(systemName: "chevron.left") }
        .disabled(!model.line.canGoBack)
        .accessibilityLabel("Back")
      Spacer()
      Button { model.goForward() } label: { Image(systemName: "chevron.right") }
        .disabled(!model.line.canGoForward)
        .accessibilityLabel("Forward")
      Spacer()
      Button { model.goToEnd() } label: { Image(systemName: "forward.end.fill") }
        .disabled(!model.line.canGoForward)
        .accessibilityLabel("End")
    }
    .font(.title2)
    .padding(.horizontal, 28)
    .padding(.bottom, 6)
  }

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    ToolbarItem(placement: .topBarTrailing) {
      Menu {
        if let model {
          Button {
            navigation.openInAnalysis(
              start: game.startPosition, moves: game.moves, index: model.index, orientation: model.orientation)
          } label: {
            Label("Open in analysis board", systemImage: "magnifyingglass")
          }
        }
        if model?.report != nil {
          Button {
            showReport = true
          } label: {
            Label("Full report", systemImage: "chart.bar.doc.horizontal")
          }
          Button {
            game.clearReview()
            Task { await model?.loadReport() }
            analyzer.enqueue([game.gameID], first: true)
          } label: {
            Label("Analyze again", systemImage: "arrow.clockwise")
          }
        }
        if let link = game.url.flatMap(URL.init(string:)) {
          Link(destination: link) {
            Label("Open on chess.com", systemImage: "safari")
          }
        }
        Button {
          UIPasteboard.general.string = pgnText
        } label: {
          Label("Copy PGN", systemImage: "doc.on.doc")
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
    }
  }

  /// Minimal PGN of the game (tags + moves).
  private var pgnText: String {
    var position = game.startPosition
    var parts: [String] = []
    for (ply, move) in game.moves.enumerated() {
      guard let played = position.play(move) else { break }
      if position.sideToMove == .black || ply == 0 {
        let number = position.sideToMove == .black ? position.fullmoveNumber : position.fullmoveNumber - 1
        parts.append(position.sideToMove == .black ? "\(number)." : "\(number)...")
      }
      parts.append(played.san)
    }
    var tags = [
      "[White \"\(game.white)\"]", "[Black \"\(game.black)\"]", "[Result \"\(game.result)\"]",
    ]
    if let fen = game.startFEN { tags += ["[SetUp \"1\"]", "[FEN \"\(fen)\"]"] }
    return tags.joined(separator: "\n") + "\n\n" + parts.joined(separator: " ") + " " + game.result
  }
}
