import ChessCore
import SwiftUI

/// Create and edit the repertoire: step through it on the board, add moves by playing them,
/// see how often club players choose each move, import PGN and view the move tree.
struct RepertoireBuilderView: View {
  @Environment(OpeningStore.self) private var store
  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue
  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue

  @State private var side: Side
  /// Moves from the start position to the shown position.
  @State private var path: [ChessMove]
  @State private var showImport = false
  @State private var showTree = false
  @State private var confirmClear = false

  init(side: Side, startMoves: [ChessMove] = []) {
    _side = State(initialValue: side)
    _path = State(initialValue: startMoves)
  }

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }
  private var book: RepertoireBook { store.book(side) }

  /// The moves of `path` with the positions they are played in; stops at an illegal move.
  private var steps: [(move: ChessMove, san: String, position: ChessPosition)] {
    var result: [(move: ChessMove, san: String, position: ChessPosition)] = []
    var current = ChessPosition()
    for move in path {
      var next = current
      guard let played = next.play(move) else { break }
      result.append((move, played.san, current))
      current = next
    }
    return result
  }

  private var position: ChessPosition {
    guard let last = steps.last, let next = last.position.playing(last.move) else { return ChessPosition() }
    return next
  }

  private var missingCount: Int {
    steps.filter { !book.contains($0.move, at: $0.position) }.count
  }

  var body: some View {
    let position = self.position
    let bookMoves = book.moves(at: position)
    VStack(spacing: 0) {
      BoardView(
        position: position,
        orientation: side,
        lastMove: path.last,
        arrows: arrows(bookMoves),
        onMove: { path.append($0) }
      )
      .padding(.horizontal, 8)
      .padding(.top, 8)

      navigationBar(bookMoves)

      List {
        if missingCount > 0 {
          Section {
            Button {
              addPath()
            } label: {
              Label("Add this line to my repertoire", systemImage: "plus.circle.fill")
            }
          } footer: {
            Text("^[\(missingCount) new move](inflect: true)")
          }
        }
        movesSection(position: position, bookMoves: bookMoves)
        popularSection(position: position, bookMoves: bookMoves)
      }
      .listStyle(.insetGrouped)
    }
    .navigationTitle(Text(side.repertoireTitle))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .toolbar {
      ToolbarItem(placement: .principal) {
        Picker("Side", selection: $side) {
          Text("White").tag(Side.white)
          Text("Black").tag(Side.black)
        }
        .pickerStyle(.segmented)
        .frame(width: 180)
      }
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button {
            showImport = true
          } label: {
            Label("Import PGN", systemImage: "square.and.arrow.down")
          }
          Button {
            showTree = true
          } label: {
            Label("Move tree", systemImage: "list.bullet.indent")
          }
          Button(role: .destructive) {
            confirmClear = true
          } label: {
            Label("Delete repertoire", systemImage: "trash")
          }
        } label: {
          Label("More", systemImage: "ellipsis.circle")
        }
      }
    }
    .sheet(isPresented: $showImport) {
      ImportRepertoireSheet(side: side)
    }
    .sheet(isPresented: $showTree) {
      MoveTreeSheet(book: book, notation: notation) { moves in
        path = moves
        showTree = false
      }
    }
    .confirmationDialog(
      "Delete the whole repertoire for this side, including practice progress?",
      isPresented: $confirmClear, titleVisibility: .visible
    ) {
      Button("Delete", role: .destructive) {
        store.clear(side)
        path = []
      }
    }
    .onChange(of: side) { path = [] }
  }

  private func arrows(_ bookMoves: [BookMove]) -> [BoardArrow] {
    bookMoves.enumerated().compactMap { index, bookMove in
      guard let move = bookMove.move else { return nil }
      return BoardArrow(from: move.from, to: move.to, color: lessonArrowColor.opacity(index == 0 ? 0.85 : 0.4))
    }
  }

  private func navigationBar(_ bookMoves: [BookMove]) -> some View {
    HStack(spacing: 18) {
      Button {
        path = []
      } label: {
        Label("Start position", systemImage: "backward.end.fill")
          .labelStyle(.iconOnly)
      }
      .disabled(path.isEmpty)
      Button {
        path.removeLast()
      } label: {
        Label("Back", systemImage: "chevron.backward")
          .labelStyle(.iconOnly)
      }
      .disabled(path.isEmpty)
      Text(verbatim: lineText(steps.map { ($0.san, $0.position) }, notation: notation))
        .font(.footnote.monospacedDigit())
        .lineLimit(1)
        .truncationMode(.head)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        if let move = bookMoves.first?.move { path.append(move) }
      } label: {
        Label("Forward", systemImage: "chevron.forward")
          .labelStyle(.iconOnly)
      }
      .disabled(bookMoves.isEmpty)
    }
    .padding(.horizontal)
    .padding(.vertical, 8)
  }

  private func movesSection(position: ChessPosition, bookMoves: [BookMove]) -> some View {
    Section {
      if bookMoves.isEmpty {
        Text("No repertoire moves here yet. Play a move on the board, then add it.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      ForEach(Array(bookMoves.enumerated()), id: \.element.uci) { index, bookMove in
        Button {
          if let move = bookMove.move { path.append(move) }
        } label: {
          HStack {
            Text(verbatim: moveLabel(bookMove.san, in: position, notation: notation))
              .fontWeight(index == 0 ? .semibold : .regular)
            if index == 0 && bookMoves.count > 1 {
              Text("main move")
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let share = store.popularity?.share(of: bookMove.uci, at: position) {
              Text(verbatim: "\(Int((share * 100).rounded())) %")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
        .tint(.primary)
        .swipeActions {
          Button(role: .destructive) {
            store.edit(side) { $0.remove(bookMove.uci, at: position) }
          } label: {
            Label("Delete", systemImage: "trash")
          }
        }
        .contextMenu {
          if index > 0 {
            Button {
              store.edit(side) { $0.makeMain(bookMove.uci, at: position) }
            } label: {
              Label("Make main move", systemImage: "arrow.up")
            }
          }
          Button(role: .destructive) {
            store.edit(side) { $0.remove(bookMove.uci, at: position) }
          } label: {
            Label("Delete", systemImage: "trash")
          }
        }
      }
      if let note = bookMoves.first?.note.text(for: language) {
        Text(verbatim: note)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    } header: {
      if position.sideToMove == side {
        Text("Your move here")
      } else {
        Text("Replies you have prepared for")
      }
    } footer: {
      if !bookMoves.isEmpty {
        Text("Swipe to delete a move (and everything after it). Touch and hold for more.")
      }
    }
  }

  private func popularSection(position: ChessPosition, bookMoves: [BookMove]) -> some View {
    let entries = store.popularity?.moves(at: position) ?? []
    let total = max(1, entries.reduce(0) { $0 + $1.count })
    let others = entries.filter { entry in !bookMoves.contains { $0.uci == entry.uci } }
    return Section {
      if store.popularity == nil {
        Text("Move statistics are not available.")
          .foregroundStyle(.secondary)
      } else if entries.isEmpty {
        Text("Not enough club games reach this position.")
          .foregroundStyle(.secondary)
      } else if others.isEmpty {
        Text("All common moves are in your repertoire.")
          .foregroundStyle(.secondary)
      }
      ForEach(others.prefix(6), id: \.uci) { entry in
        if let move = ChessMove(uci: entry.uci), let san = position.playingSAN(move) {
          HStack {
            Button {
              path.append(move)
            } label: {
              Text(verbatim: moveLabel(san, in: position, notation: notation))
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            Spacer()
            Text(verbatim: "\(Int((Double(entry.count) / Double(total) * 100).rounded())) %")
              .font(.caption)
              .foregroundStyle(.secondary)
            Button {
              path.append(move)
              addPath()
            } label: {
              Label("Add", systemImage: "plus.circle")
                .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
          }
        }
      }
    } header: {
      Text("Popular with club players")
    } footer: {
      if !entries.isEmpty {
        Text("From \(total) lichess games, players rated 1500–1900 (about 1200–1600 on chess.com).")
      }
    }
  }

  /// Adds every move of the shown line that is not yet in the repertoire.
  private func addPath() {
    let steps = self.steps
    store.edit(side) { book in
      for step in steps {
        book.add(step.move, at: step.position)
      }
    }
  }
}

extension ChessPosition {
  /// English SAN of a legal move, or nil.
  func playingSAN(_ move: ChessMove) -> String? {
    var copy = self
    return copy.play(move)?.san
  }
}

/// The repertoire as a tree: each row is a sequence of moves up to the next branch.
struct MoveTreeSheet: View {
  let book: RepertoireBook
  let notation: NotationStyle
  let onSelect: ([ChessMove]) -> Void
  @Environment(\.dismiss) private var dismiss

  private struct Row: Identifiable {
    let id: Int
    let depth: Int
    let text: String
    let moves: [ChessMove]
    let transposes: Bool
  }

  private var rows: [Row] {
    var rows: [Row] = []
    var visited: Set<String> = [ChessPosition().positionKey]

    func walk(_ start: ChessPosition, moves: [ChessMove], depth: Int) {
      for bookMove in book.moves(at: start) {
        var segment: [(san: String, position: ChessPosition)] = []
        var position = start
        var line = moves
        var current: BookMove? = bookMove
        var transposes = false
        while let item = current, let move = item.move, let next = position.playing(move), line.count < 80 {
          segment.append((item.san, position))
          line.append(move)
          position = next
          if !visited.insert(next.positionKey).inserted {
            transposes = !book.moves(at: next).isEmpty
            break
          }
          let continuations = book.moves(at: next)
          current = continuations.count == 1 ? continuations[0] : nil
        }
        rows.append(
          Row(
            id: rows.count, depth: depth, text: lineText(segment, notation: notation), moves: line,
            transposes: transposes))
        if !transposes, book.moves(at: position).count > 1 {
          walk(position, moves: line, depth: depth + 1)
        }
      }
    }

    walk(ChessPosition(), moves: [], depth: 0)
    return rows
  }

  var body: some View {
    NavigationStack {
      Group {
        let rows = self.rows
        if rows.isEmpty {
          ContentUnavailableView("No moves yet", systemImage: "list.bullet.indent")
        } else {
          List(rows) { row in
            Button {
              onSelect(row.moves)
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.text)
                  .font(.footnote.monospacedDigit())
                  .foregroundStyle(.primary)
                if row.transposes {
                  Text("transposes to another line")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
              }
              .padding(.leading, CGFloat(min(row.depth, 8)) * 14)
            }
          }
          .listStyle(.plain)
        }
      }
      .navigationTitle("Move tree")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}
