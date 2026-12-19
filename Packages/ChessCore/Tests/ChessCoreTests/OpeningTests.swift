import Foundation
import XCTest

@testable import ChessCore

/// Deterministic random numbers (SplitMix64) for planner and bot tests.
struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

private func position(_ sans: String) -> ChessPosition {
  var position = ChessPosition()
  for san in sans.split(separator: " ") {
    position = position.playing(position.move(fromSAN: String(san))!)!
  }
  return position
}

private func tree(_ pgn: String) -> PGNTree {
  PGNTreeParser.parse(pgn)[0]
}

final class PGNTreeTests: XCTestCase {
  func testVariationsBecomeSiblings() {
    let parsed = tree("1. e4 e5 (1... c5 2. Nf3 d6) 2. Nf3 Nc6 *")
    XCTAssertNil(parsed.error)
    XCTAssertEqual(parsed.moves.map(\.san), ["e4"])
    XCTAssertEqual(parsed.moves[0].children.map(\.san), ["e5", "c5"])
    XCTAssertEqual(parsed.lines.map { $0.map(\.san) }, [["e4", "e5", "Nf3", "Nc6"], ["e4", "c5", "Nf3", "d6"]])
  }

  func testNestedVariations() {
    let parsed = tree("1. d4 d5 2. c4 (2. Bf4 Nf6 (2... c5 3. e3) 3. e3) 2... e6 *")
    let afterD5 = parsed.moves[0].children[0]
    XCTAssertEqual(afterD5.children.map(\.san), ["c4", "Bf4"])
    XCTAssertEqual(afterD5.children[0].children.map(\.san), ["e6"])
    XCTAssertEqual(afterD5.children[1].children.map(\.san), ["Nf6", "c5"])
    XCTAssertEqual(afterD5.children[1].children[1].children.map(\.san), ["e3"])
    XCTAssertEqual(parsed.lines.count, 3)
  }

  func testCommentsAndStartComment() {
    let parsed = tree("{Intro} 1. e4 {en: Best by test} {de: Bester Zug} e5 *")
    XCTAssertEqual(parsed.startComments, ["Intro"])
    let note = LocalizedText(comments: parsed.moves[0].comments)
    XCTAssertEqual(note.text(for: "en"), "Best by test")
    XCTAssertEqual(note.text(for: "de"), "Bester Zug")
    XCTAssertEqual(note.text(for: "fr"), "Best by test")
  }

  func testCommentWithoutLanguageCountsForAll() {
    let note = LocalizedText(comments: ["Develops a piece."])
    XCTAssertEqual(note.text(for: "de"), "Develops a piece.")
  }

  func testIllegalMoveInVariationIsSkipped() {
    let parsed = tree("1. e4 e5 (1... Ke7 2. d4) 2. Nf3 *")
    XCTAssertNotNil(parsed.error)
    XCTAssertEqual(parsed.lines.map { $0.map(\.san) }, [["e4", "e5", "Nf3"]])
  }

  func testRepeatedMovesAreMerged() {
    let parsed = tree("1. e4 e5 (1... e5 2. Nf3) 2. Nc3 *")
    XCTAssertEqual(parsed.moves[0].children.count, 1)
    XCTAssertEqual(parsed.moves[0].children[0].children.map(\.san), ["Nf3", "Nc3"])
  }

  func testSeveralGamesTagsAndNotation() {
    let games = PGNTreeParser.parse(
      """
      [Event "One"]

      1.e4 e5 2.Nf3 Nc6 3.Bc4 Bc5 4.0-0 *

      [Event "Two"]

      1. d4! d5?! *
      """)
    XCTAssertEqual(games.count, 2)
    XCTAssertEqual(games[0].tags["Event"], "One")
    XCTAssertEqual(games[0].lines.first?.last?.san, "O-O")
    XCTAssertEqual(games[1].lines.first?.map(\.san), ["d4", "d5"])
  }
}

final class RepertoireTests: XCTestCase {
  private let whitePGN = "1. d4 d5 (1... Nf6 2. Bf4) 2. Bf4 Nf6 3. e3 *"

  func testMergeAndCards() {
    var book = RepertoireBook(side: .white)
    XCTAssertEqual(book.merge(tree(whitePGN)), 7)
    XCTAssertEqual(book.moves(at: ChessPosition()).map(\.san), ["d4"])
    XCTAssertEqual(book.moves(at: position("d4")).map(\.san), ["d5", "Nf6"])
    XCTAssertEqual(book.cardPositions().count, 4)
    // Merging again adds nothing.
    XCTAssertEqual(book.merge(tree(whitePGN)), 0)
  }

  func testTranspositionsShareMoves() {
    var book = RepertoireBook(side: .white)
    book.merge(tree("1. d4 Nf6 2. Bf4 d5 3. e3 *"))
    book.merge(tree("1. d4 d5 2. Bf4 Nf6 *"))
    // Both orders reach the same position, which already has 3.e3.
    XCTAssertEqual(book.moves(at: position("d4 d5 Bf4 Nf6")).map(\.san), ["e3"])
  }

  func testRemovePrunesUnreachablePositions() {
    var book = RepertoireBook(side: .white)
    book.merge(tree(whitePGN))
    book.remove(ChessMove(uci: "d7d5")!.uci, at: position("d4"))
    XCTAssertTrue(book.moves(at: position("d4 d5")).isEmpty)
    XCTAssertTrue(book.moves(at: position("d4 d5 Bf4 Nf6")).isEmpty)
    XCTAssertEqual(book.cardPositions().count, 2)
  }

  func testAddMakeMainAndCodable() throws {
    var book = RepertoireBook(side: .black)
    XCTAssertTrue(book.add(ChessMove(uci: "e2e4")!, at: ChessPosition()))
    XCTAssertTrue(book.add(ChessMove(uci: "c7c5")!, at: position("e4")))
    XCTAssertTrue(book.add(ChessMove(uci: "e7e5")!, at: position("e4")))
    XCTAssertFalse(book.add(ChessMove(uci: "e7e4")!, at: position("e4")))
    book.makeMain("e7e5", at: position("e4"))
    XCTAssertEqual(book.moves(at: position("e4")).map(\.san), ["e5", "c5"])

    let data = try JSONEncoder().encode(book)
    XCTAssertEqual(try JSONDecoder().decode(RepertoireBook.self, from: data), book)
  }

  func testCheckFindsDeviations() {
    var book = RepertoireBook(side: .white)
    book.merge(tree("1. d4 d5 2. Bf4 Nf6 3. e3 *"))
    func moves(_ sans: String) -> [ChessMove] {
      var position = ChessPosition()
      return sans.split(separator: " ").map { san in
        let move = position.move(fromSAN: String(san))!
        position = position.playing(move)!
        return move
      }
    }
    let (owner, before) = RepertoireCheck.check(book: book, moves: moves("d4 d5 c4 e6"))
    XCTAssertEqual(owner, .ownerLeft(ply: 2, played: "c4", expected: ["Bf4"]))
    XCTAssertEqual(before.positionKey, position("d4 d5").positionKey)
    XCTAssertEqual(RepertoireCheck.check(book: book, moves: moves("d4 e5")).0, .opponentLeft(ply: 1, played: "e5"))
    XCTAssertEqual(RepertoireCheck.check(book: book, moves: moves("d4 d5 Bf4 Nf6 e3 e6")).0, .followed(plies: 5))
    XCTAssertEqual(RepertoireCheck.check(book: book, moves: moves("d4 d5")).0, .followed(plies: 2))
  }

  func testPopularityTable() {
    let start = ChessPosition()
    let key = start.positionKey
    let popularity = MovePopularity(tsv: "# note\n\(key)\te2e4:75 d2d4:25\nbad line\n")
    XCTAssertEqual(popularity.positionCount, 1)
    XCTAssertEqual(popularity.moves(at: start).first?.uci, "e2e4")
    XCTAssertEqual(popularity.share(of: "d2d4", at: start) ?? 0, 0.25, accuracy: 1e-9)
    XCTAssertEqual(popularity.share(of: "g1f3", at: start), 0)
    XCTAssertNil(popularity.share(of: "e7e5", at: position("e4")))
  }
}

final class FSRSTests: XCTestCase {
  private let fsrs = FSRS()
  private let day: TimeInterval = 86_400
  private let start = Date(timeIntervalSince1970: 1_800_000_000)

  func testNewCards() {
    let good = fsrs.review(nil, rating: .good, at: start)
    XCTAssertEqual(good.stability, 3.173, accuracy: 1e-9)
    XCTAssertEqual(good.difficulty, 7.1949 - exp(0.5345 * 2) + 1, accuracy: 1e-9)
    XCTAssertEqual(good.due.timeIntervalSince(start), 3 * day, accuracy: 1)
    XCTAssertEqual(good.reps, 1)

    let again = fsrs.review(nil, rating: .again, at: start)
    XCTAssertEqual(again.stability, 0.40255, accuracy: 1e-9)
    XCTAssertEqual(again.due.timeIntervalSince(start), FSRS.relearnDelay, accuracy: 1)
    XCTAssertGreaterThan(again.difficulty, good.difficulty)
  }

  func testRetrievabilityIsNinetyPercentAfterStability() {
    XCTAssertEqual(fsrs.retrievability(stability: 5, days: 5), 0.9, accuracy: 1e-9)
    XCTAssertEqual(fsrs.retrievability(stability: 5, days: 0), 1, accuracy: 1e-9)
    XCTAssertEqual(fsrs.interval(stability: 5), 5)
  }

  func testSuccessfulReviewsGrowTheInterval() {
    var card = fsrs.review(nil, rating: .good, at: start)
    var date = start
    var lastInterval = 0.0
    for _ in 0..<4 {
      date = card.due
      let next = fsrs.review(card, rating: .good, at: date)
      let interval = next.due.timeIntervalSince(date) / day
      XCTAssertGreaterThan(next.stability, card.stability)
      XCTAssertGreaterThan(interval, lastInterval)
      lastInterval = interval
      card = next
    }
    XCTAssertEqual(card.reps, 5)
    XCTAssertGreaterThan(lastInterval, 20)
  }

  func testLapseShrinksStabilityAndComesBackSoon() {
    let learned = fsrs.review(fsrs.review(nil, rating: .good, at: start), rating: .good, at: start + 3 * day)
    let forgotten = fsrs.review(learned, rating: .again, at: learned.due)
    XCTAssertLessThan(forgotten.stability, learned.stability)
    XCTAssertEqual(forgotten.lapses, 1)
    XCTAssertEqual(forgotten.due.timeIntervalSince(learned.due), FSRS.relearnDelay, accuracy: 1)
  }

  func testHardIsShorterThanGoodAndEasyLonger() {
    let card = fsrs.review(nil, rating: .good, at: start)
    let date = card.due
    let hard = fsrs.review(card, rating: .hard, at: date).due
    let good = fsrs.review(card, rating: .good, at: date).due
    let easy = fsrs.review(card, rating: .easy, at: date).due
    XCTAssertLessThan(hard, good)
    XCTAssertLessThan(good, easy)
  }

  func testDifficultyStaysInRange() {
    var card = fsrs.review(nil, rating: .again, at: start)
    var date = start
    for _ in 0..<20 {
      date += 2 * day
      card = fsrs.review(card, rating: .again, at: date)
      XCTAssertLessThanOrEqual(card.difficulty, 10)
    }
    for _ in 0..<20 {
      date += 30 * day
      card = fsrs.review(card, rating: .easy, at: date)
      XCTAssertGreaterThanOrEqual(card.difficulty, 1)
    }
  }
}

final class PracticePlannerTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func blackBook() -> RepertoireBook {
    var book = RepertoireBook(side: .black)
    book.merge(tree("1. e4 (1. d4 Nf6 2. c4 g6) 1... d6 2. d4 Nf6 *"))
    return book
  }

  private func popularity() -> MovePopularity {
    MovePopularity(tsv: "\(ChessPosition().positionKey)\te2e4:90 d2d4:10")
  }

  func testOpponentMovesFollowPopularity() {
    let planner = PracticePlanner(book: blackBook(), cards: [:], popularity: popularity(), now: now)
    var random = SeededGenerator(state: 7)
    var e4 = 0
    for _ in 0..<1000 {
      let line = planner.nextLine(includeNew: true, using: &random)!
      XCTAssertFalse(line[0].isOwnerMove)
      XCTAssertTrue(line[1].isOwnerMove)
      XCTAssertTrue(line[1].isNew)
      if line[0].move.uci == "e2e4" { e4 += 1 }
    }
    XCTAssertEqual(Double(e4), 900, accuracy: 60)
  }

  func testDueCardsSteerTheLine() {
    let book = blackBook()
    let fsrs = FSRS()
    var cards: [String: CardState] = [:]
    // Everything after 1.e4 is learned and not due; the 1.d4 line is due.
    for card in book.cardPositions() {
      let learned = fsrs.review(nil, rating: .good, at: now)
      cards[card.positionKey] = learned
    }
    cards[position("d4").positionKey]?.due = now - 60
    let planner = PracticePlanner(book: book, cards: cards, popularity: popularity(), now: now)
    XCTAssertEqual(planner.counts().due, 1)
    XCTAssertEqual(planner.counts().new, 0)
    var random = SeededGenerator(state: 1)
    for _ in 0..<50 {
      XCTAssertEqual(planner.nextLine(includeNew: false, using: &random)?.first?.move.uci, "d2d4")
    }
  }

  func testNothingDueReturnsNilUnlessFreePractice() {
    let book = blackBook()
    var cards: [String: CardState] = [:]
    for card in book.cardPositions() {
      cards[card.positionKey] = FSRS().review(nil, rating: .good, at: now)
    }
    let planner = PracticePlanner(book: book, cards: cards, popularity: nil, now: now)
    var random = SeededGenerator(state: 3)
    XCTAssertNil(planner.nextLine(includeNew: true, using: &random))
    let free = planner.nextLine(includeNew: false, onlyDue: false, using: &random)
    XCTAssertNotNil(free)
    XCTAssertEqual(free?.filter(\.isOwnerMove).allSatisfy { !$0.isNew }, true)
  }

  func testOwnerStepAcceptsEveryRepertoireMove() {
    var book = RepertoireBook(side: .black)
    book.merge(tree("1. e4 d6 (1... g6) *"))
    let planner = PracticePlanner(book: book, cards: [:], popularity: nil, now: now)
    var random = SeededGenerator(state: 5)
    let line = planner.nextLine(includeNew: true, using: &random)!
    XCTAssertEqual(line.count, 2)
    XCTAssertEqual(line[1].move.uci, "d7d6")
    XCTAssertEqual(line[1].accepted, ["d7d6", "g7g6"])
  }
}

final class BotPlayerTests: XCTestCase {
  func testStrongBotsPickTheBestMove() {
    let lines: [(uci: String, score: EngineScore)] = [("e2e4", .centipawns(150)), ("a2a3", .centipawns(-150))]
    var random = SeededGenerator(state: 11)
    var strongBest = 0
    var weakSecond = 0
    for _ in 0..<300 {
      if BotPlayer.pick(lines, elo: 2600, using: &random) == "e2e4" { strongBest += 1 }
      if BotPlayer.pick(lines, elo: 800, using: &random) == "a2a3" { weakSecond += 1 }
    }
    XCTAssertGreaterThanOrEqual(strongBest, 298)
    XCTAssertGreaterThan(weakSecond, 0)
    XCTAssertNil(BotPlayer.pick([], elo: 1500, using: &random))
  }
}

final class LessonTests: XCTestCase {
  private func bundledLessons() throws -> [OpeningLesson] {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("../../../../App/Resources/Openings/lessons.pgn")
      .standardized
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      throw XCTSkip("lessons.pgn not found at \(url.path)")
    }
    let (lessons, errors) = OpeningLesson.load(pgn: text)
    XCTAssertEqual(errors, [])
    return lessons
  }

  func testLessonTagsAndItems() {
    let pgn = """
      [Chapter "test"]
      [Side "black"]
      [Group "e4"]
      [TitleEN "Test"]
      [TitleDE "Probe"]
      [PlansEN "One | Two |  "]

      1. e4 {en: White starts.} {de: Weiß beginnt.} d6 *
      """
    let (lessons, errors) = OpeningLesson.load(pgn: pgn)
    XCTAssertEqual(errors, [])
    XCTAssertEqual(lessons.first?.side, .black)
    XCTAssertEqual(lessons.first?.title.text(for: "de"), "Probe")
    XCTAssertEqual(OpeningLesson.items(lessons[0].plans, language: "en"), ["One", "Two"])
  }

  /// Every move of the bundled lessons is legal, every text exists in both languages,
  /// and the owner has exactly one move in every position of the merged repertoire.
  func testBundledLessons() throws {
    let lessons = try bundledLessons()
    XCTAssertGreaterThanOrEqual(lessons.count, 10)
    XCTAssertEqual(Set(lessons.map(\.id)).count, lessons.count, "duplicate chapter ids")

    for lesson in lessons {
      for text in [lesson.title, lesson.intro, lesson.plans, lesson.traps, lesson.mistakes] {
        XCTAssertNotNil(text.texts["en"], "\(lesson.id): missing English text")
        XCTAssertNotNil(text.texts["de"], "\(lesson.id): missing German text")
      }
      func checkComments(_ nodes: [PGNMoveNode]) {
        for node in nodes {
          if !node.comments.isEmpty {
            let note = LocalizedText(comments: node.comments)
            XCTAssertEqual(Set(note.texts.keys), ["en", "de"], "\(lesson.id) \(node.san): \(node.comments)")
          }
          checkComments(node.children)
        }
      }
      checkComments(lesson.tree.moves)
    }

    for side in Side.allCases {
      var book = RepertoireBook(side: side)
      for lesson in lessons where lesson.side == side { book.merge(lesson.tree) }
      XCTAssertFalse(book.isEmpty)
      for card in book.cardPositions() {
        let moves = book.moves(at: card).map(\.san)
        XCTAssertEqual(moves.count, 1, "\(side): several moves \(moves) in \(card.fen)")
      }
    }
  }
}

final class PopularityDataTests: XCTestCase {
  /// The bundled table (Tools/build-popularity.py) must use the same keys as `ChessPosition`.
  func testBundledPopularity() throws {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("../../../../App/Resources/Openings/popularity.tsv")
      .standardized
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
      throw XCTSkip("popularity.tsv not found at \(url.path)")
    }
    let popularity = MovePopularity(tsv: text)
    XCTAssertGreaterThan(popularity.positionCount, 10_000)
    XCTAssertEqual(popularity.moves(at: ChessPosition()).first?.uci, "e2e4")
    XCTAssertGreaterThan(popularity.share(of: "e7e5", at: position("e4")) ?? 0, 0.2)
    XCTAssertFalse(popularity.moves(at: position("d4 Nf6 Bf4")).isEmpty)
    XCTAssertFalse(popularity.moves(at: position("e4 d6 d4 Nf6 Nc3 g6")).isEmpty)
  }
}
