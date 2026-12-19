import ChessCore
import SwiftUI
import UniformTypeIdentifiers

/// The Openings tab: Practice, Learn lessons, the repertoire builder and the repertoire check.
struct OpeningsView: View {
  @Binding var showSettings: Bool
  @Environment(OpeningStore.self) private var store
  @AppStorage(AppSettings.Key.language) private var language = AppLanguage.german.rawValue
  @State private var importSide = Side.white
  @State private var showImport = false
  @State private var exportFile: ProgressFile?
  @State private var showExporter = false
  @State private var showImporter = false
  @State private var pendingImport: Data?
  @State private var confirmImport = false
  @State private var importMessage: LocalizedStringKey = ""
  @State private var showImportMessage = false

  var body: some View {
    NavigationStack {
      screen
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [UTType.json]) { result in
          readProgressFile(result)
        }
        .confirmationDialog(
          "Replace your repertoire and practice progress with the file?", isPresented: $confirmImport,
          titleVisibility: .visible
        ) {
          Button("Import", role: .destructive) {
            applyPendingImport()
          }
        }
        .alert(importMessage, isPresented: $showImportMessage) {
          Button("OK") {}
        }
    }
    .task { await store.load() }
  }

  private var screen: some View {
    Group {
      if store.isLoaded {
        list
      } else {
        ProgressView()
      }
    }
    .navigationTitle("Openings")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          showSettings = true
        } label: {
          Label("Settings", systemImage: "gearshape")
        }
      }
    }
    .sheet(isPresented: $showImport) {
      ImportRepertoireSheet(side: importSide)
    }
  }

  private func readProgressFile(_ result: Result<URL, Error>) {
    guard case .success(let url) = result else { return }
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else {
      showMessage("This file is not a Project Chess backup.")
      return
    }
    pendingImport = data
    if store.hasRepertoire {
      confirmImport = true
    } else {
      applyPendingImport()
    }
  }

  private func applyPendingImport() {
    guard let data = pendingImport else { return }
    pendingImport = nil
    if store.importData(data) {
      showMessage("Repertoire and progress imported.")
    } else {
      showMessage("This file is not a Project Chess backup.")
    }
  }

  private func showMessage(_ message: LocalizedStringKey) {
    importMessage = message
    showImportMessage = true
  }

  /// "project-chess-openings-2026-12-19"
  private var exportFilename: String {
    let day = Date.now.formatted(Date.ISO8601FormatStyle().year().month().day())
    return "project-chess-openings-" + day
  }

  private var progressSection: some View {
    Section {
      Button {
        if let data = store.exportData() {
          exportFile = ProgressFile(data: data)
          showExporter = true
        }
      } label: {
        Label("Export progress", systemImage: "square.and.arrow.up")
      }
      .disabled(!store.hasRepertoire)
      Button {
        showImporter = true
      } label: {
        Label("Import progress", systemImage: "square.and.arrow.down")
      }
    } header: {
      Text("Progress file")
    } footer: {
      Text(
        "Moves your repertoire and practice progress between the iPhone app and the web app on your PC: export here, import there (for example via OneDrive or email)."
      )
    }
  }

  private var list: some View {
    List {
      if !store.hasRepertoire {
        setupSection
      } else {
        practiceSection
      }
      learnSections
      repertoireSection
      progressSection
      if !store.lessonErrors.isEmpty {
        Section {
          ForEach(store.lessonErrors, id: \.self) { Text(verbatim: $0) }
        } header: {
          Text(verbatim: "lessons.pgn")
        }
        .font(.caption)
        .foregroundStyle(.red)
      }
    }
    // On the List, not the Section: modifiers on a Section are applied to each of its rows.
    .fileExporter(
      isPresented: $showExporter, document: exportFile, contentType: UTType.json, defaultFilename: exportFilename
    ) { _ in
      exportFile = nil
    }
  }

  private var setupSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 8) {
        Text("Your repertoire")
          .font(.headline)
        Text(
          "The suggested repertoire: the London System with White, the Pirc against 1.e4 and the King's Indian against 1.d4 – one setup for each colour, few long lines, typical plans. You can change every move later."
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
      }
      .padding(.vertical, 4)
      Button {
        store.useSuggestedRepertoire()
      } label: {
        Label("Use the suggested repertoire", systemImage: "sparkles")
      }
      Menu {
        Button("White repertoire") {
          importSide = .white
          showImport = true
        }
        Button("Black repertoire") {
          importSide = .black
          showImport = true
        }
      } label: {
        Label("Import PGN", systemImage: "square.and.arrow.down")
      }
      NavigationLink {
        RepertoireBuilderView(side: .white)
      } label: {
        Label("Build my own", systemImage: "hammer")
      }
    }
  }

  private var practiceSection: some View {
    Section {
      ForEach(Side.allCases, id: \.self) { side in
        if !store.book(side).isEmpty {
          NavigationLink {
            PracticeView(side: side)
          } label: {
            PracticeRow(side: side)
          }
        }
      }
    } header: {
      Text("Practice")
    } footer: {
      Text("Spaced repetition: moves you know come back later, moves you miss come back soon.")
    }
  }

  private var learnSections: some View {
    ForEach(groups, id: \.self) { group in
      Section {
        ForEach(store.lessons.filter { $0.group == group }) { lesson in
          NavigationLink {
            LessonView(lesson: lesson)
          } label: {
            LessonRow(lesson: lesson, language: language, inRepertoire: store.contains(lesson))
          }
        }
      } header: {
        Text(lessonGroupTitle(group))
      }
    }
  }

  private var repertoireSection: some View {
    Section {
      ForEach(Side.allCases, id: \.self) { side in
        NavigationLink {
          RepertoireBuilderView(side: side)
        } label: {
          HStack {
            Label(side.repertoireTitle, systemImage: side == .white ? "circle" : "circle.fill")
            Spacer()
            Text("^[\(store.book(side).cardPositions().count) move](inflect: true)")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
      NavigationLink {
        RepertoireCheckView()
      } label: {
        Label("Repertoire check", systemImage: "checklist")
      }
    } header: {
      Text("Repertoire")
    } footer: {
      Text("Repertoire check compares your chess.com games with your repertoire.")
    }
  }

  /// Lesson groups in file order.
  private var groups: [String] {
    var result: [String] = []
    for lesson in store.lessons where !result.contains(lesson.group) {
      result.append(lesson.group)
    }
    return result
  }
}

private struct PracticeRow: View {
  let side: Side
  @Environment(OpeningStore.self) private var store

  var body: some View {
    let counts = store.planner(side).counts()
    HStack {
      Label(side.repertoireTitle, systemImage: "rectangle.stack")
      Spacer()
      if counts.due > 0 {
        Text("\(counts.due) due")
          .font(.caption.weight(.semibold))
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(Color.orange.opacity(0.25), in: Capsule())
      }
      if counts.new > 0 {
        Text("\(counts.new) new")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      if counts.due == 0 && counts.new == 0 {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(.green)
      }
    }
  }
}

private struct LessonRow: View {
  let lesson: OpeningLesson
  let language: String
  let inRepertoire: Bool

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: lesson.title.text(for: language) ?? lesson.id)
        Text("^[\(lesson.lines.count) line](inflect: true)")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
      if inRepertoire {
        Image(systemName: "checkmark.circle")
          .foregroundStyle(.green)
          .accessibilityLabel(Text("In your repertoire"))
      }
    }
  }
}

/// The progress file handed to the Files app (OneDrive, iCloud Drive, On My iPhone).
nonisolated struct ProgressFile: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }
  var data: Data

  init(data: Data) { self.data = data }

  init(configuration: ReadConfiguration) throws {
    data = configuration.file.regularFileContents ?? Data()
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}
