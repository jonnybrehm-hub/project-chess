import ChessCore
import SwiftUI

/// Drills the repertoire with spaced repetition. The app plays the opponent's replies (as often
/// as club players choose them) and steers towards moves that are due; the owner finds their moves.
///
/// Ratings: first try = good, after a hint = hard, wrong = again (comes back in 10 minutes),
/// a new move shown with the arrow = hard. Moves that are not due are only rated when missed.
struct PracticeView: View {
  let side: Side

  private enum Phase { case loading, playing, lineDone, allDone }
  private enum Feedback: Equatable { case none, newMove, correct, alternative(String), wrong, hint }

  private struct Note {
    let label: String
    let text: String
  }

  @Environment(OpeningStore.self) private var store
  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue
  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue

  @State private var phase = Phase.loading
  @State private var steps: [DrillStep] = []
  @State private var index = 0
  @State private var position = ChessPosition()
  @State private var lastMove: ChessMove?
  @State private var feedback = Feedback.none
  @State private var missed = false
  @State private var hinted = false
  @State private var showArrow = false
  @State private var reverting = false
  @State private var notes: [Note] = []
  @State private var lineCorrect = 0
  @State private var lineMissed = 0
  @State private var linesDone = 0
  @State private var freePractice = false
  @State private var autoplay: Task<Void, Never>?
  @State private var showPlayOut = false

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }
  private var current: DrillStep? { steps.indices.contains(index) ? steps[index] : nil }
  private var canMove: Bool {
    phase == .playing && !reverting && current?.isOwnerMove == true
  }

  var body: some View {
    Group {
      switch phase {
      case .loading:
        ProgressView()
      case .allDone:
        allDoneView
      case .playing, .lineDone:
        drillView
      }
    }
    .navigationTitle(Text(side.repertoireTitle))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .navigationDestination(isPresented: $showPlayOut) {
      PlayOutView(start: ChessPosition(), moves: steps.map(\.move), side: side)
    }
    .onAppear {
      if phase == .loading { nextLine() }
    }
    .onDisappear { autoplay?.cancel() }
  }

  // MARK: - Views

  private var drillView: some View {
    VStack(spacing: 10) {
      header
        .padding(.horizontal)
      BoardView(
        position: position,
        orientation: side,
        lastMove: lastMove,
        arrows: arrows,
        movableSides: canMove ? [side] : [],
        onMove: attempt
      )
      .padding(.horizontal, 8)

      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          feedbackView
            .font(.subheadline)
          ForEach(notes.suffix(2), id: \.label) { note in
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: note.label)
                .font(.subheadline.weight(.semibold))
              Text(verbatim: note.text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
      }
      .frame(maxHeight: 200)

      Spacer(minLength: 0)
      buttons
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
    .padding(.top, 8)
  }

  private var header: some View {
    let counts = store.planner(side).counts()
    return HStack(spacing: 12) {
      Label {
        Text("\(counts.due) due")
      } icon: {
        Image(systemName: "clock")
      }
      Label {
        Text("\(counts.new) new")
      } icon: {
        Image(systemName: "sparkles")
      }
      Spacer()
      if freePractice {
        Text("Free practice")
          .font(.caption.weight(.semibold))
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(Color.blue.opacity(0.2), in: Capsule())
      }
    }
    .font(.caption)
    .foregroundStyle(.secondary)
  }

  private var arrows: [BoardArrow] {
    guard showArrow, !reverting, let step = current, step.isOwnerMove else { return [] }
    return [BoardArrow(from: step.move.from, to: step.move.to, color: lessonArrowColor)]
  }

  @ViewBuilder
  private var feedbackView: some View {
    if phase == .lineDone {
      VStack(alignment: .leading, spacing: 4) {
        Label("Line complete.", systemImage: "checkmark.circle.fill")
          .foregroundStyle(.green)
        Text("\(lineCorrect) correct, \(lineMissed) missed")
          .foregroundStyle(.secondary)
      }
    } else {
      switch feedback {
      case .none:
        if canMove {
          Text("Your move.")
            .foregroundStyle(.secondary)
        }
      case .newMove:
        Label("New move: play the move the arrow shows.", systemImage: "sparkles")
          .foregroundStyle(.blue)
      case .correct:
        Label("Correct!", systemImage: "checkmark.circle.fill")
          .foregroundStyle(.green)
      case .alternative(let main):
        Label("Also in your repertoire. The main move here is \(main).", systemImage: "checkmark.circle")
          .foregroundStyle(.green)
      case .wrong:
        Label("Not your repertoire move – play the move the arrow shows.", systemImage: "xmark.circle.fill")
          .foregroundStyle(.red)
      case .hint:
        if let hint = hintText {
          Label { hint } icon: { Image(systemName: "lightbulb") }
            .foregroundStyle(.yellow)
        }
      }
    }
  }

  private var hintText: Text? {
    guard let step = current, let piece = step.position.piece(at: step.move.from) else { return nil }
    switch piece.kind {
    case .pawn: return Text("Hint: move a pawn.")
    case .knight: return Text("Hint: move a knight.")
    case .bishop: return Text("Hint: move a bishop.")
    case .rook: return Text("Hint: move a rook.")
    case .queen: return Text("Hint: move your queen.")
    case .king: return Text("Hint: move your king.")
    }
  }

  private var buttons: some View {
    HStack(spacing: 12) {
      if phase == .lineDone {
        Button {
          showPlayOut = true
        } label: {
          Label("Play on", systemImage: "play.circle")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        Button {
          nextLine()
        } label: {
          Label("Next line", systemImage: "arrow.right")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
      } else {
        Button {
          hinted = true
          feedback = .hint
        } label: {
          Label("Hint", systemImage: "lightbulb")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(!canMove || hinted || showArrow)
      }
    }
    .controlSize(.large)
  }

  private var allDoneView: some View {
    let counts = store.planner(side).counts()
    return VStack(spacing: 16) {
      Image(systemName: "checkmark.seal.fill")
        .font(.system(size: 52))
        .foregroundStyle(.green)
      Text("All done for now")
        .font(.title2.weight(.semibold))
      if linesDone > 0 {
        Text("You practised ^[\(linesDone) line](inflect: true).")
          .foregroundStyle(.secondary)
      }
      if counts.new > 0 && store.newCardsLeftToday == 0 {
        Text("You have learned today's new moves. More come tomorrow.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      } else {
        Text("No moves are due. Come back tomorrow – short daily practice works best.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
      Button {
        freePractice = true
        nextLine()
      } label: {
        Label("Practise anyway", systemImage: "arrow.clockwise")
      }
      .buttonStyle(.bordered)
    }
    .padding()
  }

  // MARK: - Logic

  private func nextLine() {
    autoplay?.cancel()
    var random = SystemRandomNumberGenerator()
    let planner = store.planner(side)
    guard
      let line = planner.nextLine(
        includeNew: store.newCardsLeftToday > 0, onlyDue: !freePractice, using: &random)
    else {
      phase = .allDone
      return
    }
    steps = line
    index = 0
    position = ChessPosition()
    lastMove = nil
    notes = []
    lineCorrect = 0
    lineMissed = 0
    feedback = .none
    phase = .playing
    prepareStep()
  }

  private func prepareStep() {
    missed = false
    hinted = false
    showArrow = false
    reverting = false
    guard let step = current else {
      phase = .lineDone
      linesDone += 1
      return
    }
    if step.isOwnerMove {
      if step.isNew {
        feedback = .newMove
        showArrow = true
      } else {
        // Keep "correct" from the last move visible; clear everything else.
        switch feedback {
        case .correct, .alternative: break
        default: feedback = .none
        }
      }
    } else {
      let expected = index
      autoplay = Task {
        try? await Task.sleep(for: .milliseconds(expected == 0 ? 500 : 700))
        guard !Task.isCancelled, index == expected, phase == .playing else { return }
        playStep(step)
      }
    }
  }

  /// Plays the move of the current step and moves on.
  private func playStep(_ step: DrillStep) {
    var next = position
    guard let played = next.play(step.move) else { return }
    SoundPlayer.shared.play(for: played, status: next.status)
    if let text = step.note.text(for: language) {
      notes.append(Note(label: moveLabel(step.san, in: step.position, notation: notation), text: text))
    } else if !step.isOwnerMove, let share = store.popularity?.share(of: step.move.uci, at: step.position) {
      notes.append(
        Note(
          label: moveLabel(step.san, in: step.position, notation: notation),
          text: "\(Int((share * 100).rounded())) %"))
    }
    position = next
    lastMove = step.move
    index += 1
    prepareStep()
  }

  private func attempt(_ move: ChessMove) {
    guard canMove, let step = current else { return }
    if step.accepted.contains(move.uci) {
      if !missed {
        rateCorrect(step)
        lineCorrect += 1
        feedback =
          move == step.move
          ? .correct : .alternative(SANFormatter.format(step.san, style: notation))
      } else {
        feedback = .none
      }
      playStep(step)
      return
    }

    // Wrong: show the move, take it back and show the repertoire move.
    if !missed {
      missed = true
      lineMissed += 1
      store.review(step.cardKey, side: side, rating: .again)
    }
    feedback = .wrong
    var shown = position
    guard let played = shown.play(move) else { return }
    SoundPlayer.shared.play(for: played, status: shown.status)
    let before = position
    let previousMove = lastMove
    position = shown
    lastMove = move
    reverting = true
    let expected = index
    autoplay = Task {
      try? await Task.sleep(for: .milliseconds(800))
      guard !Task.isCancelled, index == expected else { return }
      position = before
      lastMove = previousMove
      reverting = false
      showArrow = true
    }
  }

  private func rateCorrect(_ step: DrillStep) {
    guard let card = store.cards(side)[step.cardKey] else {
      // A new move, played with the arrow: it comes back tomorrow.
      store.review(step.cardKey, side: side, rating: .hard)
      return
    }
    guard !freePractice, card.isDue(at: .now) else { return }
    store.review(step.cardKey, side: side, rating: hinted ? .hard : .good)
  }
}
