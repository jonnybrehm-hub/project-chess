import ChessCore
import Foundation
import Observation
import SwiftData

/// Imports games from the public chess.com API or pasted PGN.
/// Each monthly archive that was fetched is remembered, so "refresh" only loads new months
/// (plus the newest one again, which may have grown).
@Observable
final class GameImporter {
  enum ImportError: Error, Equatable {
    case invalidUsername, userNotFound, rateLimited, network, noGamesInPGN
  }

  enum Status: Equatable {
    case idle
    case running
    case finished(added: Int)
    case failed(ImportError)
  }

  private(set) var status: Status = .idle
  var isRunning: Bool { status == .running }

  /// Loads new games of `username`. Returns the ids of games that were added, newest first.
  @discardableResult
  func refresh(username: String, context: ModelContext) async -> [String] {
    await runChessCom(username: username, older: false, context: context)
  }

  /// Loads the next older month of games.
  @discardableResult
  func loadOlder(username: String, context: ModelContext) async -> [String] {
    await runChessCom(username: username, older: true, context: context)
  }

  /// Imports every game in `text`. Returns the ids of games that were added.
  @discardableResult
  func importPGN(_ text: String, context: ModelContext) async -> [String] {
    guard !isRunning else { return [] }
    status = .running
    let book = await OpeningBookStore.shared.book()
    let records = await Task.detached(priority: .userInitiated) {
      GameRecord.fromPGN(text, book: book)
    }.value
    guard !records.isEmpty else {
      status = .failed(.noGamesInPGN)
      return []
    }
    let added = insert(records, into: context)
    status = .finished(added: added.count)
    return added
  }

  func dismissStatus() {
    if !isRunning { status = .idle }
  }

  // MARK: - chess.com

  private func runChessCom(username: String, older: Bool, context: ModelContext) async -> [String] {
    guard !isRunning else { return [] }
    status = .running
    do {
      let added = try await importChessCom(username: username, older: older, context: context)
      status = .finished(added: added.count)
      return added
    } catch let error as ImportError {
      status = .failed(error)
    } catch {
      status = .failed(.network)
    }
    return []
  }

  private func importChessCom(username: String, older: Bool, context: ModelContext) async throws -> [String] {
    guard let archivesURL = ChessCom.archivesURL(username: username) else { throw ImportError.invalidUsername }
    let archives = try ChessCom.archiveURLs(from: try await fetch(archivesURL))

    let stateKey = "chesscom.loadedArchives." + username.trimmingCharacters(in: .whitespaces).lowercased()
    var loaded = Set(UserDefaults.standard.stringArray(forKey: stateKey) ?? [])
    let oldest = archives.firstIndex { loaded.contains($0.absoluteString) }
    let newest = archives.lastIndex { loaded.contains($0.absoluteString) }

    let targets: [URL]
    if older, let oldest {
      guard oldest > 0 else { return [] }
      targets = [archives[oldest - 1]]
    } else if let newest {
      targets = Array(archives[newest...])
    } else {
      // First import: the last three months.
      targets = Array(archives.suffix(3))
    }

    let book = await OpeningBookStore.shared.book()
    var added: [String] = []
    for url in targets.reversed() {
      let data = try await fetch(url)
      let records = try await Task.detached(priority: .userInitiated) {
        try ChessCom.games(fromArchive: data, book: book)
      }.value
      added += insert(records, into: context)
      loaded.insert(url.absoluteString)
      UserDefaults.standard.set(Array(loaded), forKey: stateKey)
    }
    return added
  }

  private func fetch(_ url: URL) async throws -> Data {
    var request = URLRequest(url: url)
    request.setValue(ChessCom.userAgent, forHTTPHeaderField: "User-Agent")
    request.timeoutInterval = 30
    let result: (Data, URLResponse)
    do {
      result = try await URLSession.shared.data(for: request)
    } catch {
      throw ImportError.network
    }
    let (data, response) = result
    switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
    case 200: return data
    case 404, 410: throw ImportError.userNotFound
    case 429: throw ImportError.rateLimited
    default: throw ImportError.network
    }
  }

  // MARK: - Storage

  /// Inserts games that are not stored yet. Returns their ids, newest first.
  private func insert(_ records: [GameRecord], into context: ModelContext) -> [String] {
    var known = Set(((try? context.fetch(FetchDescriptor<StoredGame>())) ?? []).map(\.gameID))
    var added: [GameRecord] = []
    for record in records where !known.contains(record.id) {
      known.insert(record.id)
      context.insert(StoredGame(record: record))
      added.append(record)
    }
    try? context.save()
    return added.sorted { $0.date > $1.date }.map(\.id)
  }
}

/// Loads the bundled opening book once, in the background.
final class OpeningBookStore {
  static let shared = OpeningBookStore()

  private var task: Task<OpeningBook?, Never>?

  func book() async -> OpeningBook? {
    if let task { return await task.value }
    let url = Bundle.main.url(forResource: "openings", withExtension: "tsv")
    let task = Task.detached(priority: .userInitiated) { () -> OpeningBook? in
      guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
      return OpeningBook(tsv: text)
    }
    self.task = task
    return await task.value
  }
}
