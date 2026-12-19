import ChessCore
import SwiftUI

/// A guided lesson. The owner plays their own moves (an arrow shows which), the opponent's
/// replies play by themselves, and the moves come with explanations.
struct LessonView: View {
  let lesson: OpeningLesson
  private let lines: [[PGNMoveNode]]

  private struct Note {
    let label: String
    let text: String
  }

  @Environment(OpeningStore.self) private var store
  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue
  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue

  @State private var started = false
  @State private var completed = false
  @State private var lineIndex = 0
  @State private var ply = 0
  @State private var position = ChessPosition()
  @State private var lastMove: ChessMove?
  @State private var wrongMove = false
  @State private var showIdeas = false
  @State private var showPlayOut = false
  @State private var autoplay: Task<Void, Never>?

  init(lesson: OpeningLesson) {
    self.lesson = lesson
    lines = lesson.lines
  }

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }
  private var title: String { lesson.title.text(for: language) ?? lesson.id }
  private var line: [PGNMoveNode] { lines.indices.contains(lineIndex) ? lines[lineIndex] : [] }
  private var nextNode: PGNMoveNode? { ply < line.count ? line[ply] : nil }
  private var isOwnerTurn: Bool { nextNode != nil && position.sideToMove == lesson.side }
  private var lineFinished: Bool { nextNode == nil }

  /// The moves played so far with the positions they were played in.
  private var played: [(san: String, position: ChessPosition)] {
    var items: [(san: String, position: ChessPosition)] = []
    var current = lesson.tree.start
    for node in line.prefix(ply) {
      items.append((node.san, current))
      guard let next = current.playing(node.move) else { break }
      current = next
    }
    return items
  }

  var body: some View {
    Group {
      if started {
        lessonBoard
      } else {
        intro
      }
    }
    .navigationTitle(Text(verbatim: title))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          showIdeas = true
        } label: {
          Label("Key ideas", systemImage: "lightbulb")
        }
      }
    }
    .sheet(isPresented: $showIdeas) {
      NavigationStack {
        ScrollView {
          LessonIdeasView(lesson: lesson, language: language)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Key ideas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") { showIdeas = false }
          }
        }
      }
      .presentationDetents([.medium, .large])
    }
    .navigationDestination(isPresented: $showPlayOut) {
      PlayOutView(start: lesson.tree.start, moves: line.prefix(ply).map(\.move), side: lesson.side)
    }
    .onDisappear { autoplay?.cancel() }
  }

  // MARK: - Intro and summary

  private var intro: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if completed {
          Label("Lesson complete – well done!", systemImage: "flag.checkered")
            .font(.headline)
            .foregroundStyle(.green)
        }
        Text(verbatim: title)
          .font(.title2.weight(.bold))
        if let text = lesson.intro.text(for: language) {
          Text(verbatim: text)
            .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          Label {
            Text("^[\(lines.count) line](inflect: true)")
          } icon: {
            Image(systemName: "arrow.triangle.branch")
          }
          Spacer()
          Label {
            if lesson.side == .white {
              Text("You play White")
            } else {
              Text("You play Black")
            }
          } icon: {
            Image(systemName: lesson.side == .white ? "circle" : "circle.fill")
          }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)

        Button {
          completed = false
          start(line: 0, skipShared: false)
        } label: {
          Group {
            if completed {
              Label("Start again", systemImage: "play.fill")
            } else {
              Label("Start lesson", systemImage: "play.fill")
            }
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)

        if store.contains(lesson) {
          Label("In your repertoire – it comes up in Practice.", systemImage: "checkmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(.green)
        } else {
          Button {
            store.add(lesson)
          } label: {
            Label("Add to my repertoire", systemImage: "plus.circle")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.bordered)
          .controlSize(.large)
        }

        Divider()
        LessonIdeasView(lesson: lesson, language: language)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding()
    }
  }

  // MARK: - Board

  private var lessonBoard: some View {
    VStack(spacing: 10) {
      VStack(spacing: 2) {
        Text("Line \(lineIndex + 1) of \(lines.count)")
          .font(.caption)
          .foregroundStyle(.secondary)
        Text(verbatim: played.isEmpty ? " " : lineText(played, notation: notation))
          .font(.footnote.monospacedDigit())
          .lineLimit(1)
          .truncationMode(.head)
      }
      .padding(.horizontal)

      BoardView(
        position: position,
        orientation: lesson.side,
        lastMove: lastMove,
        arrows: arrows,
        movableSides: isOwnerTurn ? [lesson.side] : [],
        onMove: attempt
      )
      .padding(.horizontal, 8)

      explanation
      Spacer(minLength: 0)
      controls
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
    .padding(.top, 8)
  }

  private var arrows: [BoardArrow] {
    guard isOwnerTurn, let node = nextNode else { return [] }
    return [BoardArrow(from: node.move.from, to: node.move.to, color: lessonArrowColor)]
  }

  /// Explanations of the last two moves (usually your move and the reply).
  private var notes: [Note] {
    let items = played
    return items.indices.suffix(2).compactMap { index in
      guard let text = LocalizedText(comments: line[index].comments).text(for: language) else { return nil }
      return Note(label: moveLabel(items[index].san, in: items[index].position, notation: notation), text: text)
    }
  }

  private var explanation: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(notes, id: \.label) { note in
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: note.label)
              .font(.subheadline.weight(.semibold))
            Text(verbatim: note.text)
              .font(.subheadline)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        status
          .font(.subheadline)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal)
    }
    .frame(maxHeight: 230)
  }

  @ViewBuilder
  private var status: some View {
    if lineFinished {
      Label("Line complete.", systemImage: "checkmark.circle.fill")
        .foregroundStyle(.green)
    } else if wrongMove {
      Label("Not this move – follow the green arrow.", systemImage: "arrow.uturn.backward")
        .foregroundStyle(.orange)
    } else if isOwnerTurn {
      Label("Your move: play the move the arrow shows.", systemImage: "hand.point.up.left")
        .foregroundStyle(.secondary)
    }
  }

  private var controls: some View {
    HStack(spacing: 12) {
      if lineFinished {
        Button {
          showPlayOut = true
        } label: {
          Label("Play on", systemImage: "play.circle")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        if lineIndex + 1 < lines.count {
          Button {
            start(line: lineIndex + 1, skipShared: true)
          } label: {
            Label("Next line", systemImage: "arrow.right")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
        } else {
          Button {
            autoplay?.cancel()
            started = false
            completed = true
          } label: {
            Label("Finish", systemImage: "flag.checkered")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
        }
      } else {
        Button {
          start(line: lineIndex, skipShared: false)
        } label: {
          Label("Restart line", systemImage: "arrow.counterclockwise")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        Button {
          start(line: lineIndex + 1, skipShared: true)
        } label: {
          Label("Skip line", systemImage: "forward")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(lineIndex + 1 >= lines.count)
      }
    }
    .controlSize(.large)
  }

  // MARK: - Logic

  /// Starts a line. With `skipShared` the moves it shares with the previous line are
  /// played at once, so the lesson continues where the lines branch.
  private func start(line index: Int, skipShared: Bool) {
    autoplay?.cancel()
    guard lines.indices.contains(index) else { return }
    lineIndex = index
    wrongMove = false
    started = true
    var shared = 0
    if skipShared, index > 0 {
      let previous = lines[index - 1]
      while shared < min(previous.count, lines[index].count) - 1, previous[shared].move == lines[index][shared].move {
        shared += 1
      }
    }
    var current = lesson.tree.start
    for node in lines[index].prefix(shared) {
      guard let next = current.playing(node.move) else { break }
      current = next
    }
    position = current
    ply = shared
    lastMove = shared > 0 ? lines[index][shared - 1].move : nil
    scheduleOpponent()
  }

  private func scheduleOpponent() {
    autoplay?.cancel()
    guard let node = nextNode, position.sideToMove != lesson.side else { return }
    let expected = (lineIndex, ply)
    autoplay = Task {
      try? await Task.sleep(for: .milliseconds(800))
      guard !Task.isCancelled, (lineIndex, ply) == expected else { return }
      play(node)
    }
  }

  private func play(_ node: PGNMoveNode) {
    var next = position
    guard let playedMove = next.play(node.move) else { return }
    SoundPlayer.shared.play(for: playedMove, status: next.status)
    position = next
    lastMove = node.move
    ply += 1
    wrongMove = false
    scheduleOpponent()
  }

  private func attempt(_ move: ChessMove) {
    guard isOwnerTurn, let node = nextNode else { return }
    if move == node.move {
      play(node)
    } else {
      wrongMove = true
    }
  }
}
