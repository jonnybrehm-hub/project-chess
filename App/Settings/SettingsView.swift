import ChessCore
import SwiftUI

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss

  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue
  @AppStorage(AppSettings.Key.boardColors) private var boardColors = BoardColors.green.rawValue
  @AppStorage(AppSettings.Key.showCoordinates) private var showCoordinates = true
  @AppStorage(AppSettings.Key.soundEnabled) private var soundEnabled = true
  @AppStorage(AppSettings.Key.hapticsEnabled) private var hapticsEnabled = true
  @AppStorage(AppSettings.Key.notation) private var notation = NotationStyle.german.rawValue
  @AppStorage(AppSettings.Key.showBestMoveArrow) private var showBestMoveArrow = true
  @AppStorage(AppSettings.Key.engineDepth) private var engineDepth = 20
  @AppStorage(AppSettings.Key.engineSeconds) private var engineSeconds = 10
  @AppStorage(AppSettings.Key.engineLines) private var engineLines = 3
  @AppStorage(AppSettings.Key.engineThreads) private var engineThreads = AppSettings.defaultThreads
  @AppStorage(AppSettings.Key.engineHashMB) private var engineHashMB = 64
  @AppStorage(AppSettings.Key.chessComUsername) private var chessComUsername = ""
  @AppStorage(AppSettings.Key.reviewDepth) private var reviewDepth = 16
  @AppStorage(AppSettings.Key.autoAnalyze) private var autoAnalyze = true

  private var maxThreads: Int { ProcessInfo.processInfo.activeProcessorCount }

  var body: some View {
    NavigationStack {
      Form {
        Section("General") {
          Picker("Language", selection: $language) {
            ForEach(AppLanguage.allCases) { lang in
              Text(verbatim: lang.displayName).tag(lang.rawValue)
            }
          }
          Picker("Notation", selection: $notation) {
            Text("German (K D T L S)").tag(NotationStyle.german.rawValue)
            Text("English (K Q R B N)").tag(NotationStyle.english.rawValue)
          }
          Toggle("Move sounds", isOn: $soundEnabled)
          Toggle("Haptics", isOn: $hapticsEnabled)
        }

        Section {
          TextField("chess.com username", text: $chessComUsername)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Toggle("Analyze new games automatically", isOn: $autoAnalyze)
          Stepper(value: $reviewDepth, in: 10...24) {
            LabeledContent("Review depth", value: "\(reviewDepth)")
          }
        } header: {
          Text("Games")
        } footer: {
          Text("Used to import your games and to show results from your side. Review depth 16 takes about a minute per game; more is slower but more precise.")
        }

        Section("Board") {
          Picker("Board colors", selection: $boardColors) {
            ForEach(BoardColors.allCases) { colors in
              Text(colors.title).tag(colors.rawValue)
            }
          }
          Toggle("Show coordinates", isOn: $showCoordinates)
          BoardView(position: ChessPosition(), movableSides: [])
            .frame(maxWidth: 180)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }

        Section {
          Stepper(value: $engineDepth, in: 8...40) {
            LabeledContent("Search depth", value: "\(engineDepth)")
          }
          Stepper(value: $engineSeconds, in: 1...60) {
            LabeledContent("Max. time per position", value: "\(engineSeconds) s")
          }
          Stepper(value: $engineLines, in: 1...5) {
            LabeledContent("Lines shown", value: "\(engineLines)")
          }
          Stepper(value: $engineThreads, in: 1...max(1, maxThreads)) {
            LabeledContent("Threads", value: "\(engineThreads)")
          }
          Picker("Hash memory", selection: $engineHashMB) {
            ForEach([16, 32, 64, 128, 256], id: \.self) { mb in
              Text(verbatim: "\(mb) MB").tag(mb)
            }
          }
          Toggle("Show best-move arrow", isOn: $showBestMoveArrow)
        } header: {
          Text("Engine")
        } footer: {
          Text("More depth and time give better evaluations but use more battery.")
        }

        Section("About") {
          LabeledContent("Version", value: appVersion)
          LabeledContent("Engine", value: "Stockfish 19 (GPLv3)")
          LabeledContent("Pieces", value: "cburnett (GPLv2+)")
          LabeledContent("Openings", value: "lichess chess-openings (CC0)")
          LabeledContent("Move statistics", value: "lichess database (CC0)")
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }

  private var appVersion: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(version) (\(build))"
  }
}
