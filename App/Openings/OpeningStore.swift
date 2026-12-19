import ChessCore
import Foundation
import Observation

/// The owner's opening repertoire (one book per side), the practice cards and the bundled
/// lessons and move popularity. Saved as JSON in Application Support, so the SwiftData
/// game store stays unchanged.
@Observable
final class OpeningStore {
  /// New moves introduced per day in Practice.
  static let newCardsPerDay = 10

  private(set) var lessons: [OpeningLesson] = []
  private(set) var lessonErrors: [String] = []
  private(set) var popularity: MovePopularity?
  private(set) var isLoaded = false
  private(set) var white = RepertoireBook(side: .white)
  private(set) var black = RepertoireBook(side: .black)
  private var whiteCards: [String: CardState] = [:]
  private var blackCards: [String: CardState] = [:]
  private var newCardDay = ""
  private var newCardCount = 0

  private struct Saved: Codable {
    var white: RepertoireBook
    var black: RepertoireBook
    var whiteCards: [String: CardState]
    var blackCards: [String: CardState]
    var newCardDay: String
    var newCardCount: Int
    /// Set in exported progress files (shared with the web app).
    var format: String? = nil
    var version: Int? = nil
  }

  private static var fileURL: URL {
    URL.applicationSupportDirectory.appending(path: "repertoire.json")
  }

  private static var today: String {
    let parts = Calendar.current.dateComponents([.year, .month, .day], from: .now)
    return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
  }

  // MARK: - Loading and saving

  func load() async {
    guard !isLoaded else { return }
    if let data = try? Data(contentsOf: Self.fileURL),
      let saved = try? JSONDecoder().decode(Saved.self, from: data)
    {
      white = saved.white
      black = saved.black
      whiteCards = saved.whiteCards
      blackCards = saved.blackCards
      newCardDay = saved.newCardDay
      newCardCount = saved.newCardCount
    }
    let lessonURL = Bundle.main.url(forResource: "lessons", withExtension: "pgn")
    let popularityURL = Bundle.main.url(forResource: "popularity", withExtension: "tsv")
    let (loaded, popularity) = await Task.detached(priority: .userInitiated) {
      () -> ((lessons: [OpeningLesson], errors: [String]), MovePopularity?) in
      let lessonText = lessonURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
      let popularityText = popularityURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
      return (OpeningLesson.load(pgn: lessonText), popularityText.map { MovePopularity(tsv: $0) })
    }.value
    lessons = loaded.lessons
    lessonErrors = loaded.errors
    self.popularity = popularity
    isLoaded = true
  }

  private func save() {
    let saved = Saved(
      white: white, black: black, whiteCards: whiteCards, blackCards: blackCards,
      newCardDay: newCardDay, newCardCount: newCardCount)
    do {
      try FileManager.default.createDirectory(
        at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
      try JSONEncoder().encode(saved).write(to: Self.fileURL, options: .atomic)
    } catch {
      print("Saving the repertoire failed: \(error)")
    }
  }

  // MARK: - Progress file

  /// Repertoire and practice progress as a JSON file. The web app reads and writes the same format.
  func exportData() -> Data? {
    let saved = Saved(
      white: white, black: black, whiteCards: whiteCards, blackCards: blackCards,
      newCardDay: newCardDay, newCardCount: newCardCount, format: "project-chess-openings", version: 1)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try? encoder.encode(saved)
  }

  /// Replaces repertoire and practice progress with an exported file.
  /// Returns false if the data is not a progress file.
  func importData(_ data: Data) -> Bool {
    guard let saved = try? JSONDecoder().decode(Saved.self, from: data),
      saved.white.side == .white, saved.black.side == .black
    else { return false }
    white = saved.white
    black = saved.black
    whiteCards = saved.whiteCards
    blackCards = saved.blackCards
    newCardDay = saved.newCardDay
    newCardCount = saved.newCardCount
    save()
    return true
  }

  // MARK: - Repertoire

  func book(_ side: Side) -> RepertoireBook { side == .white ? white : black }

  var hasRepertoire: Bool { !white.isEmpty || !black.isEmpty }

  /// Changes one book and saves.
  func edit(_ side: Side, _ change: (inout RepertoireBook) -> Void) {
    if side == .white {
      change(&white)
    } else {
      change(&black)
    }
    save()
  }

  /// Adds every suggested lesson to the repertoire.
  func useSuggestedRepertoire() {
    for lesson in lessons {
      edit(lesson.side) { $0.merge(lesson.tree) }
    }
  }

  /// Adds the moves of a lesson. Returns the number of new moves.
  @discardableResult
  func add(_ lesson: OpeningLesson) -> Int {
    var added = 0
    edit(lesson.side) { added = $0.merge(lesson.tree) }
    return added
  }

  /// Whether every move of the lesson is in the repertoire.
  func contains(_ lesson: OpeningLesson) -> Bool {
    let book = self.book(lesson.side)
    func covered(_ nodes: [PGNMoveNode], at position: ChessPosition) -> Bool {
      nodes.allSatisfy { node in
        guard book.contains(node.move, at: position), let next = position.playing(node.move) else { return false }
        return covered(node.children, at: next)
      }
    }
    return covered(lesson.tree.moves, at: lesson.tree.start)
  }

  /// Merges the games of a PGN text into a book. Returns the number of new moves, or nil
  /// if the text contains no readable game from the standard start position.
  func importPGN(_ text: String, side: Side) -> Int? {
    let trees = PGNTreeParser.parse(text).filter { $0.startsFromStandardPosition && !$0.moves.isEmpty }
    guard !trees.isEmpty else { return nil }
    var added = 0
    edit(side) { book in
      for tree in trees { added += book.merge(tree) }
    }
    return added
  }

  func clear(_ side: Side) {
    if side == .white {
      white = RepertoireBook(side: .white)
      whiteCards = [:]
    } else {
      black = RepertoireBook(side: .black)
      blackCards = [:]
    }
    save()
  }

  // MARK: - Practice

  func cards(_ side: Side) -> [String: CardState] { side == .white ? whiteCards : blackCards }

  func planner(_ side: Side, now: Date = .now) -> PracticePlanner {
    PracticePlanner(book: book(side), cards: cards(side), popularity: popularity, now: now)
  }

  var newCardsLeftToday: Int {
    newCardDay == Self.today ? max(0, Self.newCardsPerDay - newCardCount) : Self.newCardsPerDay
  }

  /// Records a practice answer for the card at `key`.
  func review(_ key: String, side: Side, rating: Rating) {
    var sideCards = cards(side)
    let isNew = sideCards[key] == nil
    sideCards[key] = FSRS().review(sideCards[key], rating: rating, at: .now)
    setCards(sideCards, side: side)
    if isNew {
      if newCardDay != Self.today {
        newCardDay = Self.today
        newCardCount = 0
      }
      newCardCount += 1
    }
    save()
  }

  /// Makes the card at `key` due now, e.g. after leaving the repertoire in a game.
  func practiseSoon(_ key: String, side: Side) {
    var sideCards = cards(side)
    if var card = sideCards[key] {
      card.due = .now
      sideCards[key] = card
    } else {
      sideCards[key] = CardState(stability: 0.5, difficulty: 6, due: .now, lastReview: .now, reps: 0, lapses: 0)
    }
    setCards(sideCards, side: side)
    save()
  }

  private func setCards(_ newCards: [String: CardState], side: Side) {
    if side == .white {
      whiteCards = newCards
    } else {
      blackCards = newCards
    }
  }
}
