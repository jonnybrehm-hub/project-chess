import ChessCore
import Foundation
import StockfishKit
import SwiftUI

/// UI language. German is the default.
enum AppLanguage: String, CaseIterable, Identifiable {
  case german = "de"
  case english = "en"

  var id: String { rawValue }

  /// Shown in its own language on purpose.
  var displayName: String { self == .german ? "Deutsch" : "English" }

  /// Also makes iOS use this language for the app from the next launch on.
  static func apply(_ code: String) {
    UserDefaults.standard.set([code], forKey: "AppleLanguages")
  }
}

enum BoardColors: String, CaseIterable, Identifiable {
  case green, brown, blue

  var id: String { rawValue }

  var light: Color {
    switch self {
    case .green: Color(hex: 0xEEEED2)
    case .brown: Color(hex: 0xF0D9B5)
    case .blue: Color(hex: 0xDEE3E6)
    }
  }

  var dark: Color {
    switch self {
    case .green: Color(hex: 0x769656)
    case .brown: Color(hex: 0xB58863)
    case .blue: Color(hex: 0x8CA2AD)
    }
  }

  var title: LocalizedStringKey {
    switch self {
    case .green: "Green"
    case .brown: "Brown"
    case .blue: "Blue"
    }
  }
}

/// Keys, defaults and typed accessors for settings stored in UserDefaults.
/// Views use `@AppStorage` with these keys; models read the typed accessors.
enum AppSettings {
  enum Key {
    static let language = "language"
    static let boardColors = "boardColors"
    static let showCoordinates = "showCoordinates"
    static let soundEnabled = "soundEnabled"
    static let hapticsEnabled = "hapticsEnabled"
    static let notation = "notation"
    static let showBestMoveArrow = "showBestMoveArrow"
    static let engineDepth = "engineDepth"
    static let engineSeconds = "engineSeconds"
    static let engineLines = "engineLines"
    static let engineThreads = "engineThreads"
    static let engineHashMB = "engineHashMB"
    static let chessComUsername = "chessComUsername"
    static let reviewDepth = "reviewDepth"
    static let autoAnalyze = "autoAnalyze"
  }

  static let defaultThreads = max(1, ProcessInfo.processInfo.activeProcessorCount - 2)

  static func registerDefaults() {
    UserDefaults.standard.register(defaults: [
      Key.language: AppLanguage.german.rawValue,
      Key.boardColors: BoardColors.green.rawValue,
      Key.showCoordinates: true,
      Key.soundEnabled: true,
      Key.hapticsEnabled: true,
      Key.notation: NotationStyle.german.rawValue,
      Key.showBestMoveArrow: true,
      Key.engineDepth: 20,
      Key.engineSeconds: 10,
      Key.engineLines: 3,
      Key.engineThreads: defaultThreads,
      Key.engineHashMB: 64,
      Key.chessComUsername: "",
      Key.reviewDepth: 16,
      Key.autoAnalyze: true,
    ])
  }

  private static var defaults: UserDefaults { .standard }

  static var notation: NotationStyle {
    NotationStyle(rawValue: defaults.string(forKey: Key.notation) ?? "") ?? .german
  }

  static var engineConfiguration: EngineConfiguration {
    EngineConfiguration(
      threads: defaults.integer(forKey: Key.engineThreads),
      hashMB: defaults.integer(forKey: Key.engineHashMB))
  }

  static var searchLimit: SearchLimit {
    .depthOrTime(
      depth: defaults.integer(forKey: Key.engineDepth),
      milliseconds: defaults.integer(forKey: Key.engineSeconds) * 1000)
  }

  static var engineLines: Int { defaults.integer(forKey: Key.engineLines) }

  /// Search depth per position in game reviews.
  static var reviewDepth: Int { defaults.integer(forKey: Key.reviewDepth) }

  static var chessComUsername: String { defaults.string(forKey: Key.chessComUsername) ?? "" }

  /// Newly imported games are analysed automatically (the newest ones).
  static var autoAnalyze: Bool { defaults.bool(forKey: Key.autoAnalyze) }
}

extension Color {
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255)
  }
}
