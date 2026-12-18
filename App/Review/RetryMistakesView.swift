import ChessCore
import StockfishKit
import SwiftUI

/// Replays positions where a mistake was made: find a better move.
/// Moves other than the stored best ones are checked with a short engine search.
struct RetryMistakesView: View {
  let puzzles: [MistakePuzzle]

  private enum Feedback: Equatable {
    case yourTurn, checking, solved, solvedAlternative, wrong, unchecked, revealed
  }

  @State private var index = 0
  @State private var position: ChessPosition
  @State private var lastMove: ChessMove?
  @State private var arrows: [BoardArrow] = []
  @State private var feedback = Feedback.yourTurn
  @State private var showHint = false
  @State private var usedSolution = false
  @State private var solvedCount = 0
  @State private var finished = false

  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue

  init(puzzles: [MistakePuzzle]) {
    self.puzzles = puzzles
    _position = State(initialValue: puzzles.first.flatMap { ChessPosition(fen: $0.fen) } ?? ChessPosition())
  }

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }
  private var puzzle: MistakePuzzle? { puzzles.indices.contains(index) ? puzzles[index] : nil }

  var body: some View {
    Group {
      if puzzles.isEmpty {
        ContentUnavailableView {
          Label("No mistakes to retry", systemImage: "checkmark.seal")
        } description: {
          Text("Analyzed games without mistakes – well played!")
        }
      } else if finished {
        finishedView
      } else if let puzzle {
        puzzleView(puzzle)
      }
    }
    .navigationTitle("Retry mistakes")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .onAppear { GameAnalyzer.shared.hold("retry") }
    .onDisappear {
      Task {
        await StockfishEngine.shared.stop()
        GameAnalyzer.shared.release("retry")
      }
    }
  }

  // MARK: - Views

  private func puzzleView(_ puzzle: MistakePuzzle) -> some View {
    VStack(spacing: 12) {
      VStack(spacing: 4) {
        Group {
          if puzzle.side == .white {
            Text("Find a better move for White")
          } else {
            Text("Find a better move for Black")
          }
        }
        .font(.headline)
        HStack(spacing: 6) {
          Text("In the game:")
          Text(verbatim: SANFormatter.format(puzzle.playedSAN, style: notation))
            .fontWeight(.semibold)
          ClassificationBadge(classification: puzzle.classification, size: 16)
          Text(puzzle.classification.title)
            .foregroundStyle(puzzle.classification.color)
        }
        .font(.subheadline)
        Text("Puzzle \(index + 1) of \(puzzles.count)")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal)

      BoardView(
        position: position,
        orientation: puzzle.side,
        lastMove: lastMove,
        arrows: arrows,
        movableSides: feedback == .yourTurn ? [puzzle.side] : [],
        onMove: { attempt($0, in: puzzle) }
      )
      .padding(.horizontal, 8)

      feedbackView(puzzle)
        .frame(minHeight: 44)
        .padding(.horizontal)

      Spacer(minLength: 0)

      buttons(puzzle)
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
    .padding(.top, 8)
  }

  @ViewBuilder
  private func feedbackView(_ puzzle: MistakePuzzle) -> some View {
    switch feedback {
    case .yourTurn:
      if showHint, let hint = hintText(puzzle) {
        Label { hint } icon: { Image(systemName: "lightbulb") }
          .foregroundStyle(.yellow)
      } else {
        Text("Your move.")
          .foregroundStyle(.secondary)
      }
    case .checking:
      HStack(spacing: 8) {
        ProgressView()
        Text("Checking your move…")
      }
    case .solved:
      Label("Correct – that's the best move!", systemImage: "checkmark.circle.fill")
        .foregroundStyle(MoveClass.best.color)
    case .solvedAlternative:
      Label("Correct – a strong move, about as good as the engine's choice.", systemImage: "checkmark.circle.fill")
        .foregroundStyle(MoveClass.excellent.color)
    case .wrong:
      Label("Not quite – try again.", systemImage: "xmark.circle.fill")
        .foregroundStyle(MoveClass.mistake.color)
    case .unchecked:
      Label("Couldn't check this move – try again.", systemImage: "exclamationmark.triangle")
        .foregroundStyle(.orange)
    case .revealed:
      Label("The best move is shown on the board.", systemImage: "eye")
        .foregroundStyle(.secondary)
    }
  }

  private func buttons(_ puzzle: MistakePuzzle) -> some View {
    HStack(spacing: 12) {
      switch feedback {
      case .solved, .solvedAlternative, .revealed:
        Button {
          next()
        } label: {
          Group {
            if index + 1 < puzzles.count {
              Label("Next puzzle", systemImage: "arrow.right")
            } else {
              Label("Finish", systemImage: "flag.checkered")
            }
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
      default:
        Button {
          showHint = true
        } label: {
          Label("Hint", systemImage: "lightbulb")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(showHint || feedback != .yourTurn)
        Button {
          reveal(puzzle)
        } label: {
          Label("Show solution", systemImage: "eye")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(feedback == .checking)
      }
    }
    .controlSize(.large)
  }

  private var finishedView: some View {
    VStack(spacing: 16) {
      Image(systemName: "flag.checkered")
        .font(.system(size: 48))
        .foregroundStyle(Color.accentColor)
      Text("Solved \(solvedCount) of \(puzzles.count)")
        .font(.title2.weight(.semibold))
      Text("Mistakes you solve now are less likely to happen in your next game.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      Button("Start again") {
        solvedCount = 0
        finished = false
        load(0)
      }
      .buttonStyle(.borderedProminent)
    }
    .padding()
  }

  // MARK: - Logic

  private func hintText(_ puzzle: MistakePuzzle) -> Text? {
    guard let best = ChessMove(uci: puzzle.bestMove),
      let piece = ChessPosition(fen: puzzle.fen)?.piece(at: best.from)
    else { return nil }
    switch piece.kind {
    case .pawn: return Text("Hint: move a pawn.")
    case .knight: return Text("Hint: move a knight.")
    case .bishop: return Text("Hint: move a bishop.")
    case .rook: return Text("Hint: move a rook.")
    case .queen: return Text("Hint: move your queen.")
    case .king: return Text("Hint: move your king.")
    }
  }

  private func attempt(_ move: ChessMove, in puzzle: MistakePuzzle) {
    guard let start = ChessPosition(fen: puzzle.fen) else { return }
    var next = start
    guard let played = next.play(move) else { return }
    position = next
    lastMove = move
    arrows = []
    SoundPlayer.shared.play(for: played, status: next.status)

    if let verdict = puzzle.verdict(for: move, scoreAfter: nil) {
      apply(verdict, puzzle: puzzle)
      return
    }
    feedback = .checking
    let puzzleID = puzzle.id
    let answer = next
    Task {
      var score: EngineScore?
      if let terminal = PositionEvaluation.terminal(answer) {
        score = terminal.score
      } else {
        do {
          try await EngineLoader.start(configuration: AppSettings.engineConfiguration)
          let result = await StockfishEngine.shared.evaluate(
            fen: answer.fen, limit: .depthOrTime(depth: 16, milliseconds: 2500))
          score = result?.lines.first?.score
        } catch {
          score = nil
        }
      }
      guard self.puzzle?.id == puzzleID, feedback == .checking else { return }
      if let score, let verdict = puzzle.verdict(for: move, scoreAfter: score) {
        apply(verdict, puzzle: puzzle)
      } else {
        feedback = .unchecked
        resetAfterDelay(puzzleID: puzzleID, from: .unchecked)
      }
    }
  }

  private func apply(_ verdict: MistakePuzzle.Verdict, puzzle: MistakePuzzle) {
    switch verdict {
    case .solved, .solvedAlternative:
      feedback = verdict == .solved ? .solved : .solvedAlternative
      if !usedSolution { solvedCount += 1 }
      if let best = ChessMove(uci: puzzle.bestMove), verdict == .solvedAlternative {
        arrows = [BoardArrow(from: best.from, to: best.to, color: Color(hex: 0x15781B).opacity(0.6))]
      }
    case .wrong:
      feedback = .wrong
      resetAfterDelay(puzzleID: puzzle.id, from: .wrong)
    }
  }

  /// Puts the puzzle position back after a wrong answer.
  private func resetAfterDelay(puzzleID: String, from state: Feedback) {
    Task {
      try? await Task.sleep(for: .milliseconds(900))
      guard self.puzzle?.id == puzzleID, feedback == state, let puzzle else { return }
      position = ChessPosition(fen: puzzle.fen) ?? position
      lastMove = nil
      feedback = .yourTurn
    }
  }

  private func reveal(_ puzzle: MistakePuzzle) {
    guard let start = ChessPosition(fen: puzzle.fen), let best = ChessMove(uci: puzzle.bestMove) else { return }
    usedSolution = true
    var next = start
    if let played = next.play(best) {
      position = next
      lastMove = best
      SoundPlayer.shared.play(for: played, status: next.status)
    }
    arrows = [BoardArrow(from: best.from, to: best.to, color: Color(hex: 0x15781B))]
    feedback = .revealed
  }

  private func next() {
    if index + 1 < puzzles.count {
      load(index + 1)
    } else {
      finished = true
    }
  }

  private func load(_ newIndex: Int) {
    index = newIndex
    position = puzzles.indices.contains(newIndex) ? ChessPosition(fen: puzzles[newIndex].fen) ?? ChessPosition() : ChessPosition()
    lastMove = nil
    arrows = []
    feedback = .yourTurn
    showHint = false
    usedSolution = false
  }
}

/// Puzzles from the owner's mistakes in recently analyzed games.
struct RetryAllMistakesView: View {
  let games: [StoredGame]
  let username: String
  @State private var puzzles: [MistakePuzzle]?

  var body: some View {
    Group {
      if let puzzles {
        RetryMistakesView(puzzles: puzzles)
      } else {
        ProgressView()
      }
    }
    .task {
      guard puzzles == nil else { return }
      puzzles = await Self.loadPuzzles(games: games, username: username)
    }
  }

  static func loadPuzzles(games: [StoredGame], username: String, limit: Int = 30) async -> [MistakePuzzle] {
    let inputs = games.filter { $0.isAnalyzed }.prefix(40).compactMap {
      game -> (id: String, start: ChessPosition, moves: [ChessMove], evaluations: [PositionEvaluation], book: Int, side: Side?)? in
      guard let evaluations = game.evaluations else { return nil }
      return (
        id: game.gameID, start: game.startPosition, moves: game.moves, evaluations: evaluations,
        book: game.bookPlies, side: game.userSide(username: username))
    }
    let puzzles = await Task.detached(priority: .userInitiated) { () -> [MistakePuzzle] in
      inputs.flatMap { input -> [MistakePuzzle] in
        guard
          let report = GameReport.build(
            start: input.start, moves: input.moves, evaluations: input.evaluations, bookPlies: input.book)
        else { return [] }
        return report.puzzles(gameID: input.id, side: input.side, evaluations: input.evaluations, start: input.start)
      }
    }.value
    return Array(puzzles.prefix(limit))
  }
}
