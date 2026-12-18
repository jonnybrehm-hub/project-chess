import ChessCore
import StockfishKit
import SwiftUI
import UIKit

struct AnalysisView: View {
  @Binding var showSettings: Bool

  @Environment(AppNavigation.self) private var navigation
  @State private var showFENPrompt = false
  @State private var fenInput = ""
  @State private var showInvalidFEN = false

  @Environment(\.scenePhase) private var scenePhase
  @AppStorage(AppSettings.Key.notation) private var notationRaw = NotationStyle.german.rawValue
  @AppStorage(AppSettings.Key.showBestMoveArrow) private var showBestMoveArrow = true
  @AppStorage(AppSettings.Key.hapticsEnabled) private var hapticsEnabled = true
  @AppStorage(AppSettings.Key.engineDepth) private var engineDepth = 20
  @AppStorage(AppSettings.Key.engineSeconds) private var engineSeconds = 10
  @AppStorage(AppSettings.Key.engineLines) private var engineLines = 3
  @AppStorage(AppSettings.Key.engineThreads) private var engineThreads = AppSettings.defaultThreads
  @AppStorage(AppSettings.Key.engineHashMB) private var engineHashMB = 64

  private var notation: NotationStyle { NotationStyle(rawValue: notationRaw) ?? .german }
  private var model: AnalysisModel { navigation.analysis }
  /// The engine only runs while this tab is on screen; game analysis pauses meanwhile.
  private var usesEngine: Bool {
    navigation.selection == .analysis && scenePhase == .active && model.engineEnabled
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 10) {
        EngineLinesView(model: model, notation: notation)
          .padding(.horizontal)

        HStack(spacing: 6) {
          EvalBar(score: model.engineEnabled ? model.whiteScore : nil, orientation: model.orientation)
            .frame(width: 18)
          BoardView(
            position: model.position,
            orientation: model.orientation,
            lastMove: model.line.lastMove?.move,
            arrows: model.arrows(showBestMove: showBestMoveArrow && model.engineEnabled),
            onMove: { model.play($0) }
          )
        }
        .padding(.horizontal, 8)

        StatusLine(status: model.line.status, sideToMove: model.position.sideToMove)

        MoveListView(line: model.line, notation: notation) { model.go(to: $0) }

        Spacer(minLength: 0)

        controls
      }
      .padding(.vertical, 8)
      .navigationTitle("Analysis")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { toolbarContent }
      .alert("Set up from FEN", isPresented: $showFENPrompt) {
        TextField("Paste a FEN", text: $fenInput)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        Button("Load") {
          if !model.load(fen: fenInput) { showInvalidFEN = true }
        }
        Button("Cancel", role: .cancel) {}
      }
      .alert("Invalid FEN", isPresented: $showInvalidFEN) {
        Button("OK", role: .cancel) {}
      }
    }
    .sensoryFeedback(trigger: model.line.currentIndex) { _, _ in
      hapticsEnabled ? .impact(weight: .light) : nil
    }
    .onAppear { updateEngineUse() }
    .onChange(of: usesEngine) { updateEngineUse() }
    .onChange(of: engineSettingsSignature) { if usesEngine { model.restartAnalysis() } }
  }

  private func updateEngineUse() {
    if usesEngine {
      GameAnalyzer.shared.hold("analysis")
      model.restartAnalysis()
    } else {
      model.pauseEngine()
      GameAnalyzer.shared.release("analysis")
    }
  }

  /// Changes whenever an engine setting changes, so the analysis restarts with it.
  private var engineSettingsSignature: [Int] {
    [engineDepth, engineSeconds, engineLines, engineThreads, engineHashMB]
  }

  private var controls: some View {
    HStack {
      Button { model.flip() } label: { Image(systemName: "arrow.up.arrow.down") }
        .accessibilityLabel("Flip board")
      Spacer()
      Button { model.goToStart() } label: { Image(systemName: "backward.end.fill") }
        .disabled(!model.line.canGoBack)
        .accessibilityLabel("Start")
      Spacer()
      Button { model.goBack() } label: { Image(systemName: "chevron.left") }
        .disabled(!model.line.canGoBack)
        .accessibilityLabel("Back")
      Spacer()
      Button { model.goForward() } label: { Image(systemName: "chevron.right") }
        .disabled(!model.line.canGoForward)
        .accessibilityLabel("Forward")
      Spacer()
      Button { model.goToEnd() } label: { Image(systemName: "forward.end.fill") }
        .disabled(!model.line.canGoForward)
        .accessibilityLabel("End")
    }
    .font(.title2)
    .padding(.horizontal, 28)
    .padding(.bottom, 4)
  }

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Menu {
        Button {
          model.reset()
        } label: {
          Label("New board", systemImage: "plus.square")
        }
        Button {
          fenInput = UIPasteboard.general.string ?? ""
          showFENPrompt = true
        } label: {
          Label("Set up from FEN", systemImage: "square.and.pencil")
        }
        Button {
          UIPasteboard.general.string = model.position.fen
        } label: {
          Label("Copy FEN", systemImage: "doc.on.doc")
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
    }
    ToolbarItem(placement: .topBarTrailing) {
      Button {
        showSettings = true
      } label: {
        Label("Settings", systemImage: "gearshape")
      }
    }
  }
}

/// "White to move", or the result once the game is over.
private struct StatusLine: View {
  let status: GameStatus
  let sideToMove: Side

  var body: some View {
    Text(text)
      .font(.subheadline.weight(status.isOver ? .semibold : .regular))
      .foregroundStyle(status.isOver ? .primary : .secondary)
  }

  private var text: LocalizedStringKey {
    switch status {
    case .ongoing: sideToMove == .white ? "White to move" : "Black to move"
    case .checkmate(let winner): winner == .white ? "Checkmate – White wins" : "Checkmate – Black wins"
    case .stalemate: "Stalemate – draw"
    case .insufficientMaterial: "Draw by insufficient material"
    case .fiftyMoveRule: "Draw by fifty-move rule"
    case .threefoldRepetition: "Draw by repetition"
    }
  }
}
