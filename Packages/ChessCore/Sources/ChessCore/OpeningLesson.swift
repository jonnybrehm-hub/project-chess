import Foundation

/// A guided opening lesson: one chapter of the bundled lesson file (`lessons.pgn`).
///
/// Each chapter is a PGN game with variations. Tags hold the texts (`TitleEN`, `TitleDE`,
/// `IntroEN`, `PlansEN`, `TrapsEN`, `MistakesEN`, … with points separated by ` | `),
/// `Chapter` (id), `Side` (`white`/`black`) and `Group`. Comments are `{en: …} {de: …}`.
public struct OpeningLesson: Sendable, Identifiable {
  public let id: String
  /// The side the owner plays in this lesson.
  public let side: Side
  /// Section of the lesson list, e.g. `white`, `e4`, `d4`.
  public let group: String
  public let title: LocalizedText
  public let intro: LocalizedText
  public let plans: LocalizedText
  public let traps: LocalizedText
  public let mistakes: LocalizedText
  public let tree: PGNTree

  public init?(tree: PGNTree) {
    guard tree.error == nil, tree.startsFromStandardPosition,
      let id = tree.tags["Chapter"], let side = tree.tags["Side"].flatMap({ Side(rawValue: $0.lowercased()) })
    else { return nil }
    self.id = id
    self.side = side
    self.tree = tree
    group = tree.tags["Group"] ?? side.rawValue
    func text(_ name: String) -> LocalizedText {
      var texts: [String: String] = [:]
      for language in ["en", "de"] {
        if let value = tree.tags[name + language.uppercased()], !value.isEmpty { texts[language] = value }
      }
      return LocalizedText(texts)
    }
    title = text("Title")
    intro = text("Intro")
    plans = text("Plans")
    traps = text("Traps")
    mistakes = text("Mistakes")
  }

  /// Every lesson in a PGN file; chapters with errors are reported in `errors`.
  public static func load(pgn: String) -> (lessons: [OpeningLesson], errors: [String]) {
    var lessons: [OpeningLesson] = []
    var errors: [String] = []
    for tree in PGNTreeParser.parse(pgn) {
      if let lesson = OpeningLesson(tree: tree) {
        lessons.append(lesson)
      } else {
        errors.append("\(tree.tags["Chapter"] ?? "?"): \(tree.error ?? "missing tags")")
      }
    }
    return (lessons, errors)
  }

  /// The lines of the lesson: main line first, then each variation.
  public var lines: [[PGNMoveNode]] { tree.lines }

  /// Points of a list text such as `plans`, split at ` | `.
  public static func items(_ text: LocalizedText, language: String) -> [String] {
    guard let value = text.text(for: language) else { return [] }
    return value.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }
}
