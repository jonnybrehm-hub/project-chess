import ChessCore
import SwiftUI

/// Arrow colour for "play this move".
let lessonArrowColor = Color(hex: 0x15781B)

extension Side {
  var repertoireTitle: LocalizedStringKey {
    self == .white ? "White repertoire" : "Black repertoire"
  }
}

/// Section title of a lesson group (`Group` tag of lessons.pgn).
func lessonGroupTitle(_ group: String) -> LocalizedStringKey {
  switch group {
  case "white": "White: London System"
  case "e4": "Black against 1.e4: Pirc Defence"
  case "d4": "Black against 1.d4 and others: King's Indian"
  default: LocalizedStringKey(group)
  }
}

/// "5. Nf3" or "5… Nf6" for a move played in `position`, in the chosen notation.
func moveLabel(_ san: String, in position: ChessPosition, notation: NotationStyle) -> String {
  let number = position.fullmoveNumber
  let text = SANFormatter.format(san, style: notation)
  return position.sideToMove == .white ? "\(number). \(text)" : "\(number)… \(text)"
}

/// The moves of a line written out, e.g. "1. d4 Nf6 2. Bf4".
func lineText(_ moves: [(san: String, position: ChessPosition)], notation: NotationStyle) -> String {
  var parts: [String] = []
  for (index, item) in moves.enumerated() {
    let text = SANFormatter.format(item.san, style: notation)
    if item.position.sideToMove == .white {
      parts.append("\(item.position.fullmoveNumber). \(text)")
    } else if index == 0 {
      parts.append("\(item.position.fullmoveNumber)… \(text)")
    } else {
      parts.append(text)
    }
  }
  return parts.joined(separator: " ")
}

/// Plans, traps and common mistakes of a lesson.
struct LessonIdeasView: View {
  let lesson: OpeningLesson
  let language: String

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      section("Plans", systemImage: "map", color: .blue, text: lesson.plans)
      section("Traps and tricks", systemImage: "exclamationmark.triangle", color: .orange, text: lesson.traps)
      section("Common mistakes", systemImage: "xmark.octagon", color: .red, text: lesson.mistakes)
    }
  }

  @ViewBuilder
  private func section(_ title: LocalizedStringKey, systemImage: String, color: Color, text: LocalizedText) -> some View {
    let items = OpeningLesson.items(text, language: language)
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        Label(title, systemImage: systemImage)
          .font(.headline)
          .foregroundStyle(color)
        ForEach(items, id: \.self) { item in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "•")
              .foregroundStyle(color)
            Text(verbatim: item)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }
}

/// Paste or type PGN with variations to add to a repertoire.
struct ImportRepertoireSheet: View {
  let side: Side
  @Environment(OpeningStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var text = ""
  @State private var result: Int?
  @State private var failed = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextEditor(text: $text)
            .font(.system(.footnote, design: .monospaced))
            .frame(minHeight: 220)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
          PasteButton(payloadType: String.self) { strings in
            if let first = strings.first { text = first }
          }
        } header: {
          Text(side.repertoireTitle)
        } footer: {
          Text("Lines and variations are added to your repertoire. Moves you already have stay as they are.")
        }
        if let result {
          Label {
            Text("Added ^[\(result) new move](inflect: true).")
          } icon: {
            Image(systemName: "checkmark.circle.fill")
          }
            .foregroundStyle(.green)
        }
        if failed {
          Label("No readable moves found. Paste PGN that starts from the normal start position.", systemImage: "exclamationmark.triangle")
            .foregroundStyle(.orange)
        }
      }
      .navigationTitle("Import PGN")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Import") {
            if let added = store.importPGN(text, side: side) {
              result = added
              failed = false
            } else {
              result = nil
              failed = true
            }
          }
          .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
  }
}
