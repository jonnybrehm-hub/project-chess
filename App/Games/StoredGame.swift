import ChessCore
import Foundation
import SwiftData

/// An imported game with its saved review. Lives only on the phone.
@Model
final class StoredGame {
  @Attribute(.unique) var gameID: String
  var sourceRaw: String
  var url: String?
  var white: String
  var black: String
  var whiteElo: Int?
  var blackElo: Int?
  /// `1-0`, `0-1`, `1/2-1/2` or `*`.
  var result: String
  var terminationRaw: String?
  var timeClassRaw: String
  var timeControl: String?
  var date: Date
  /// nil for the standard starting position.
  var startFEN: String?
  /// Moves in UCI, separated by spaces.
  var uciMoves: String
  /// Remaining clock seconds after each move, comma separated (empty entries if unknown).
  var clocks: String?
  var eco: String?
  var openingName: String?
  var bookPlies: Int
  var importedAt: Date

  // Review (nil until analysed)
  @Attribute(.externalStorage) var evaluationsData: Data? = nil
  var analysisDepth: Int? = nil
  var analyzedAt: Date? = nil
  var accuracyWhite: Double? = nil
  var accuracyBlack: Double? = nil
  var ratingWhite: Int? = nil
  var ratingBlack: Int? = nil
  /// Mistakes + misses + blunders per side.
  var mistakesWhite: Int? = nil
  var mistakesBlack: Int? = nil

  init(record: GameRecord) {
    gameID = record.id
    sourceRaw = record.source.rawValue
    url = record.url
    white = record.white
    black = record.black
    whiteElo = record.whiteElo
    blackElo = record.blackElo
    result = record.result
    terminationRaw = record.termination?.rawValue
    timeClassRaw = record.timeClass.rawValue
    timeControl = record.timeControl
    date = record.date
    startFEN = record.startFEN
    uciMoves = record.moves.map(\.uci).joined(separator: " ")
    clocks = record.clocks.map { $0.map { String($0) } ?? "" }.joined(separator: ",")
    eco = record.opening?.eco
    openingName = record.opening?.name
    bookPlies = record.bookPlies
    importedAt = Date()
  }

  // MARK: - Derived values

  var timeClass: TimeClass { TimeClass(rawValue: timeClassRaw) ?? .unknown }
  var termination: Termination? { terminationRaw.flatMap(Termination.init(rawValue:)) }
  var isAnalyzed: Bool { analyzedAt != nil }

  var startPosition: ChessPosition {
    startFEN.flatMap(ChessPosition.init(fen:)) ?? ChessPosition()
  }

  var moves: [ChessMove] {
    uciMoves.split(separator: " ").compactMap { ChessMove(uci: String($0)) }
  }

  var opening: Opening? {
    guard let eco, let openingName else { return nil }
    return Opening(eco: eco, name: openingName)
  }

  var evaluations: [PositionEvaluation]? {
    evaluationsData.flatMap { try? JSONDecoder().decode([PositionEvaluation].self, from: $0) }
  }

  var winner: Side? {
    switch result {
    case "1-0": .white
    case "0-1": .black
    default: nil
    }
  }

  /// The side the owner played, recognised by the chess.com username.
  func userSide(username: String) -> Side? {
    let name = username.trimmingCharacters(in: .whitespaces).lowercased()
    guard !name.isEmpty else { return nil }
    if white.lowercased() == name { return .white }
    if black.lowercased() == name { return .black }
    return nil
  }

  func outcome(for side: Side) -> GameOutcome? {
    guard result != "*" else { return nil }
    guard let winner else { return .draw }
    return winner == side ? .win : .loss
  }

  func name(of side: Side) -> String { side == .white ? white : black }
  func elo(of side: Side) -> Int? { side == .white ? whiteElo : blackElo }
  func accuracy(of side: Side) -> Double? { side == .white ? accuracyWhite : accuracyBlack }
  func mistakes(of side: Side) -> Int? { side == .white ? mistakesWhite : mistakesBlack }

  /// All moves applied, cursor at the start.
  func makeLine() -> GameLine {
    var line = GameLine(start: startPosition)
    for move in moves {
      if line.play(move) == nil { break }
    }
    line.goToStart()
    return line
  }

  /// Saves a finished review and its summary numbers.
  func storeReview(evaluations: [PositionEvaluation], depth: Int) {
    guard
      let report = GameReport.build(
        start: startPosition, moves: moves, evaluations: evaluations, bookPlies: bookPlies)
    else { return }
    evaluationsData = try? JSONEncoder().encode(evaluations)
    analysisDepth = depth
    analyzedAt = Date()
    accuracyWhite = report.accuracyWhite
    accuracyBlack = report.accuracyBlack
    ratingWhite = report.estimatedRatingWhite
    ratingBlack = report.estimatedRatingBlack
    mistakesWhite = report.moves.filter { $0.side == .white && $0.classification.isMistake }.count
    mistakesBlack = report.moves.filter { $0.side == .black && $0.classification.isMistake }.count
  }

  func clearReview() {
    evaluationsData = nil
    analysisDepth = nil
    analyzedAt = nil
    accuracyWhite = nil
    accuracyBlack = nil
    ratingWhite = nil
    ratingBlack = nil
    mistakesWhite = nil
    mistakesBlack = nil
  }
}

enum GameOutcome { case win, loss, draw }
