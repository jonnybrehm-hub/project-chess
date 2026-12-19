import ChessCore
import StockfishKit
import SwiftUI

/// Play on from the end of an opening line against a bot of the chosen strength, to learn the
/// middlegame that follows. The bot picks among Stockfish's best lines; weaker bots choose
/// worse moves more often (until the human-like bots of milestone 4 arrive).
struct PlayOutView: View {
  let side: Side
  private let openingPlies: Int

  @Environment(AppNavigation.self) private var navigation
  @AppStorage("playOutElo") private var elo = 1500

  @State private var line: GameLine
  @State private var thinking = false
  @State private var engineFailed = false
  @State private var generation = 0
  @State private var botTask: Task<Void, Never>?

  private static let levels = [800, 1000, 1200, 1500, 1800, 2000, 2200]

  init(start: ChessPosition, moves: [ChessMove], side: Side) {
    self.side = side
    var line = GameLine(start: start)
    for move in moves {
      if line.play(move) == nil { break }
    }
    openingPlies = line.currentIndex
    _line = State(initialValue: line)
  }

  private var position: ChessPosition { line.currentPosition }
  private var status: GameStatus { line.status }
  private var canMove: Bool { !thinking && !status.isOver && position.sideToMove == side }

  /// The latest earlier position where it was the owner's turn.
  private var takeBackIndex: Int? {
    stride(from: line.currentIndex - 1, through: openingPlies, by: -1)
      .first { line.position(at: $0).sideToMove == side }
  }

  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Label {
          Text("Bot \(elo)")
        } icon: {
          Image(systemName: "cpu")
        }
        .font(.subheadline.weight(.semibold))
        Spacer()
        Picker("Bot strength", selection: $elo) {
          ForEach(Self.levels, id: \.self) { level in
            Text(verbatim: "\(level)").tag(level)
          }
        }
        .pickerStyle(.menu)
      }
      .padding(.horizontal)

      BoardView(
        position: position,
        orientation: side,
        lastMove: line.lastMove?.move,
        movableSides: canMove ? [side] : [],
        onMove: play
      )
      .padding(.horizontal, 8)

      statusView
        .font(.subheadline)
        .frame(minHeight: 44)
        .padding(.horizontal)

      Spacer(minLength: 0)
      buttons
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
    .padding(.top, 8)
    .navigationTitle("Play on")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .onAppear {
      GameAnalyzer.shared.hold("playout")
      botMoveIfNeeded()
    }
    .onDisappear {
      botTask?.cancel()
      thinking = false
      Task {
        await StockfishEngine.shared.stop()
        GameAnalyzer.shared.release("playout")
      }
    }
  }

  @ViewBuilder
  private var statusView: some View {
    switch status {
    case .checkmate(let winner):
      if winner == side {
        Label("Checkmate – you win!", systemImage: "crown.fill")
          .foregroundStyle(.green)
      } else {
        Label("Checkmate – the bot wins.", systemImage: "flag.fill")
          .foregroundStyle(.red)
      }
    case .stalemate:
      Label("Stalemate – draw.", systemImage: "equal.circle")
    case .insufficientMaterial, .fiftyMoveRule, .threefoldRepetition:
      Label("Draw.", systemImage: "equal.circle")
    case .ongoing:
      if thinking {
        HStack(spacing: 8) {
          ProgressView()
          Text("The bot is thinking…")
        }
      } else if engineFailed {
        Label("The bot could not move.", systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
      } else if position.sideToMove == side {
        Text("Your move.")
          .foregroundStyle(.secondary)
      }
    }
  }

  private var buttons: some View {
    VStack(spacing: 10) {
      HStack(spacing: 12) {
        Button {
          takeBack()
        } label: {
          Label("Take back", systemImage: "arrow.uturn.backward")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(takeBackIndex == nil)
        if engineFailed {
          Button {
            botMoveIfNeeded()
          } label: {
            Label("Try again", systemImage: "arrow.clockwise")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
        } else {
          Button {
            restart()
          } label: {
            Label("Restart", systemImage: "arrow.counterclockwise")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .disabled(line.currentIndex == openingPlies)
        }
      }
      Button {
        let moves = line.moves.prefix(line.currentIndex).map(\.move)
        navigation.openInAnalysis(start: line.startPosition, moves: moves, index: moves.count, orientation: side)
      } label: {
        Label("Open in analysis board", systemImage: "magnifyingglass")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
    }
    .controlSize(.large)
  }

  // MARK: - Logic

  private func play(_ move: ChessMove) {
    guard canMove, let played = line.play(move) else { return }
    SoundPlayer.shared.play(for: played, status: line.status)
    botMoveIfNeeded()
  }

  private func botMoveIfNeeded() {
    guard !thinking, !status.isOver, position.sideToMove != side else { return }
    thinking = true
    engineFailed = false
    generation += 1
    let expected = generation
    let fen = position.fen
    let strength = elo
    botTask = Task {
      try? await Task.sleep(for: .milliseconds(400))
      let choice = await Self.botMove(fen: fen, elo: strength)
      guard !Task.isCancelled, generation == expected else { return }
      thinking = false
      guard let uci = choice, let move = ChessMove(uci: uci), let played = line.play(move) else {
        engineFailed = true
        return
      }
      SoundPlayer.shared.play(for: played, status: line.status)
    }
  }

  /// Stockfish's five best moves, one picked by `BotPlayer` for the bot's strength.
  private static func botMove(fen: String, elo: Int) async -> String? {
    do {
      try await EngineLoader.start(configuration: AppSettings.engineConfiguration)
    } catch {
      return nil
    }
    guard
      let snapshot = await StockfishEngine.shared.evaluate(
        fen: fen, limit: .depthOrTime(depth: 12, milliseconds: 1500), multiPV: 5)
    else { return nil }
    let candidates = snapshot.lines.compactMap { engineLine -> (uci: String, score: EngineScore)? in
      guard let move = engineLine.pv.first else { return nil }
      return (move, engineLine.score)
    }
    var random = SystemRandomNumberGenerator()
    return BotPlayer.pick(candidates, elo: elo, using: &random) ?? snapshot.bestMove
  }

  private func takeBack() {
    guard let target = takeBackIndex else { return }
    generation += 1
    botTask?.cancel()
    thinking = false
    engineFailed = false
    line.go(to: target)
  }

  private func restart() {
    generation += 1
    botTask?.cancel()
    thinking = false
    engineFailed = false
    line.go(to: openingPlies)
    botMoveIfNeeded()
  }
}
