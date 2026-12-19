import ChessCore
import SwiftData
import SwiftUI

/// Compares the imported games with the repertoire: where did the owner or the opponent leave
/// it? Missed positions go into practice, unknown replies can be prepared in the builder.
struct RepertoireCheckView: View {
  @Environment(OpeningStore.self) private var store
  @Query private var storedGames: [StoredGame]
  @AppStorage(AppSettings.Key.chessComUsername) private var username = ""
  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue
  @State private var practised: Set<String> = []

  private struct Item: Identifiable {
    let game: StoredGame
    let side: Side
    let deviation: RepertoireDeviation
    /// The position before the deviating move.
    let position: ChessPosition
    let moves: [ChessMove]

    var id: String { game.gameID }
  }

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }

  private var items: [Item] {
    let standardStart = ChessPosition().positionKey
    return storedGames.sorted { $0.date > $1.date }.prefix(60).compactMap { game -> Item? in
      guard let side = game.userSide(username: username),
        game.startPosition.positionKey == standardStart
      else { return nil }
      let book = store.book(side)
      guard !book.isEmpty else { return nil }
      let moves = game.moves
      let (deviation, position) = RepertoireCheck.check(book: book, moves: moves)
      return Item(game: game, side: side, deviation: deviation, position: position, moves: moves)
    }
  }

  var body: some View {
    let items = self.items
    Group {
      if username.trimmingCharacters(in: .whitespaces).isEmpty {
        ContentUnavailableView {
          Label("No chess.com username", systemImage: "person.crop.circle.badge.questionmark")
        } description: {
          Text("Enter your chess.com username in Settings and import your games first.")
        }
      } else if !store.hasRepertoire {
        ContentUnavailableView {
          Label("No repertoire yet", systemImage: "book")
        } description: {
          Text("Set up your repertoire in the Openings tab first.")
        }
      } else if items.isEmpty {
        ContentUnavailableView {
          Label("No games to check", systemImage: "list.bullet.rectangle")
        } description: {
          Text("Import your chess.com games in the Games tab.")
        }
      } else {
        List {
          summary(items)
          Section("Recent games") {
            ForEach(items) { item in
              row(item)
            }
          }
        }
      }
    }
    .navigationTitle("Repertoire check")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func summary(_ items: [Item]) -> some View {
    var ownerLeft = 0
    var opponentLeft = 0
    var followed = 0
    for item in items {
      switch item.deviation {
      case .ownerLeft: ownerLeft += 1
      case .opponentLeft: opponentLeft += 1
      case .followed: followed += 1
      }
    }
    return Section {
      HStack {
        stat(ownerLeft, color: .red, title: Text("You left it"))
        stat(opponentLeft, color: .orange, title: Text("Opponent left it"))
        stat(followed, color: .green, title: Text("Stayed in it"))
      }
      .padding(.vertical, 4)
    } footer: {
      Text("Based on your last ^[\(items.count) game](inflect: true).")
    }
  }

  private func stat(_ value: Int, color: Color, title: Text) -> some View {
    VStack(spacing: 2) {
      Text(verbatim: "\(value)")
        .font(.title2.weight(.semibold).monospacedDigit())
        .foregroundStyle(color)
      title
        .font(.caption2)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
  }

  @ViewBuilder
  private func row(_ item: Item) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Circle()
          .fill(item.side == .white ? Color(white: 0.95) : Color(white: 0.15))
          .overlay(Circle().stroke(Color.secondary, lineWidth: 0.5))
          .frame(width: 9, height: 9)
        Text(verbatim: item.game.name(of: item.side.opposite))
          .font(.subheadline.weight(.semibold))
          .lineLimit(1)
        Spacer()
        Text(item.game.date, format: .dateTime.day().month())
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      deviationText(item)
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
      actions(item)
    }
    .padding(.vertical, 2)
  }

  private func deviationText(_ item: Item) -> Text {
    switch item.deviation {
    case .ownerLeft(_, let played, let expected):
      let move = moveLabel(played, in: item.position, notation: notation)
      let book = expected.map { SANFormatter.format($0, style: notation) }.joined(separator: ", ")
      return Text("You left your repertoire with \(move). Your repertoire move: \(book).")
    case .opponentLeft(_, let played):
      let move = moveLabel(played, in: item.position, notation: notation)
      return Text("Your opponent left your repertoire with \(move). You have no prepared reply yet.")
    case .followed(let plies):
      if plies >= item.moves.count {
        return Text("The whole game stayed in your repertoire.")
      }
      return Text("In your repertoire for ^[\((plies + 1) / 2) move](inflect: true) – then your prepared lines end.")
    }
  }

  @ViewBuilder
  private func actions(_ item: Item) -> some View {
    switch item.deviation {
    case .ownerLeft:
      if practised.contains(item.id) {
        Label("Added to practice – it comes up next time.", systemImage: "checkmark.circle.fill")
          .font(.caption)
          .foregroundStyle(.green)
      } else {
        Button {
          store.practiseSoon(item.position.positionKey, side: item.side)
          practised.insert(item.id)
        } label: {
          Label("Practise this position", systemImage: "rectangle.stack.badge.plus")
            .font(.caption.weight(.semibold))
        }
        .buttonStyle(.borderless)
      }
    case .opponentLeft(let ply, _):
      NavigationLink {
        RepertoireBuilderView(side: item.side, startMoves: Array(item.moves.prefix(ply + 1)))
      } label: {
        Label("Prepare a reply", systemImage: "plus.circle")
          .font(.caption.weight(.semibold))
          .foregroundStyle(Color.accentColor)
      }
    case .followed(let plies):
      if plies < item.moves.count, plies > 0 {
        NavigationLink {
          RepertoireBuilderView(side: item.side, startMoves: Array(item.moves.prefix(plies)))
        } label: {
          Label("Extend your repertoire here", systemImage: "plus.circle")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.accentColor)
        }
      }
    }
  }
}
