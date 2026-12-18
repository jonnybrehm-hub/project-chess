/// A linear sequence of moves from a start position, with a cursor for browsing.
/// Playing a move while browsing an earlier position replaces the rest of the line,
/// unless it is the same move that already follows.
public struct GameLine: Sendable, Equatable {
  public private(set) var moves: [PlayedMove] = []
  private var positions: [ChessPosition]
  /// Number of moves applied to reach the shown position (0...moves.count).
  public private(set) var currentIndex = 0

  public init(start: ChessPosition = ChessPosition()) {
    positions = [start]
  }

  public var startPosition: ChessPosition { positions[0] }
  public var currentPosition: ChessPosition { positions[currentIndex] }
  public var lastMove: PlayedMove? { currentIndex > 0 ? moves[currentIndex - 1] : nil }
  public var canGoBack: Bool { currentIndex > 0 }
  public var canGoForward: Bool { currentIndex < moves.count }

  /// Status of the shown position, including threefold repetition.
  public var status: GameStatus {
    let positionStatus = currentPosition.status
    if positionStatus != .ongoing { return positionStatus }
    let key = currentPosition.positionKey
    let occurrences = positions[0...currentIndex].filter { $0.positionKey == key }.count
    return occurrences >= 3 ? .threefoldRepetition : .ongoing
  }

  @discardableResult
  public mutating func play(_ move: ChessMove) -> PlayedMove? {
    if canGoForward, moves[currentIndex].move == move {
      currentIndex += 1
      return moves[currentIndex - 1]
    }
    var next = currentPosition
    guard let played = next.play(move) else { return nil }
    moves.removeSubrange(currentIndex...)
    positions.removeSubrange((currentIndex + 1)...)
    moves.append(played)
    positions.append(next)
    currentIndex += 1
    return played
  }

  public mutating func goBack() { if canGoBack { currentIndex -= 1 } }
  public mutating func goForward() { if canGoForward { currentIndex += 1 } }
  public mutating func goToStart() { currentIndex = 0 }
  public mutating func goToEnd() { currentIndex = moves.count }
  public mutating func go(to index: Int) { currentIndex = max(0, min(moves.count, index)) }

  /// Position after `index` moves.
  public func position(at index: Int) -> ChessPosition { positions[index] }
}
