import CStockfish
import ChessCore
import Foundation

/// How long a search may run.
public enum SearchLimit: Sendable, Hashable {
  case depth(Int)
  case time(milliseconds: Int)
  /// Stops at whichever limit is reached first.
  case depthOrTime(depth: Int, milliseconds: Int)
  case nodes(Int)

  var uciArguments: String {
    switch self {
    case .depth(let d): "depth \(d)"
    case .time(let ms): "movetime \(ms)"
    case .depthOrTime(let d, let ms): "depth \(d) movetime \(ms)"
    case .nodes(let n): "nodes \(n)"
    }
  }
}

public struct EngineConfiguration: Sendable, Hashable {
  public var threads: Int
  public var hashMB: Int

  public init(threads: Int, hashMB: Int) {
    self.threads = threads
    self.hashMB = hashMB
  }
}

/// One principal variation of the current search.
public struct EngineLine: Sendable, Hashable, Identifiable {
  public var id: Int { multiPV }
  public let multiPV: Int
  public let depth: Int
  /// From the side to move's point of view.
  public let score: EngineScore
  /// Moves in UCI notation.
  public let pv: [String]
}

/// Progress of a running (or finished) analysis.
public struct AnalysisSnapshot: Sendable, Hashable {
  public let fen: String
  /// Sorted by `multiPV` (best line first).
  public let lines: [EngineLine]
  public let nodesPerSecond: Int?
  /// Set once the search has finished.
  public let bestMove: String?
  /// True if the search ended early because it was stopped or replaced by a newer request.
  public let wasStopped: Bool

  public var depth: Int { lines.first?.depth ?? 0 }
  public var isFinished: Bool { bestMove != nil }
}

public enum EngineError: Error, Equatable {
  case networkFileMissing(String)
}

/// The single Stockfish instance of this process.
///
/// Requests are serialised: a new analysis stops the running search and waits for its
/// `bestmove` before starting, because Stockfish blocks its command loop when it receives
/// `go` while still searching.
public actor StockfishEngine {
  public static let shared = StockfishEngine()

  private struct Job {
    let fen: String
    let continuation: AsyncStream<AnalysisSnapshot>.Continuation
    var lines: [Int: EngineLine] = [:]
    var nodesPerSecond: Int?
    var stopRequested = false
  }

  private var started = false
  private var appliedConfiguration: EngineConfiguration?
  private var searching = false
  private var requestCounter = 0
  private var job: Job?
  private var waiters: [(prefix: String, continuation: CheckedContinuation<String, Never>)] = []

  private init() {}

  public var isStarted: Bool { started }

  /// Starts the engine (once) and applies the configuration.
  /// Stockfish terminates the whole process if it searches without a network, so the file is checked first.
  public func start(networkFile: URL, configuration: EngineConfiguration) async throws {
    if started {
      await configure(configuration)
      return
    }
    guard FileManager.default.fileExists(atPath: networkFile.path) else {
      throw EngineError.networkFileMissing(networkFile.path)
    }
    started = true

    let (lines, lineContinuation) = AsyncStream.makeStream(of: String.self)
    let relay = OutputRelay(continuation: lineContinuation)
    Task {
      for await line in lines {
        self.handle(line)
      }
    }
    // The relay is retained forever: the engine lives as long as the process.
    sf_start(forwardEngineOutput, Unmanaged.passRetained(relay).toOpaque())

    send("uci")
    _ = await waitFor("uciok")
    send("setoption name EvalFile value \(networkFile.path)")
    await configure(configuration)
  }

  /// Applies threads and hash size. Safe to call often; does nothing if unchanged.
  public func configure(_ configuration: EngineConfiguration) async {
    guard started, configuration != appliedConfiguration else { return }
    await waitUntilIdle()
    appliedConfiguration = configuration
    send("setoption name Threads value \(max(1, configuration.threads))")
    send("setoption name Hash value \(max(1, configuration.hashMB))")
    send("isready")
    _ = await waitFor("readyok")
  }

  /// Analyses `fen` and streams snapshots until the limit is reached or a newer request replaces it.
  public func analyze(fen: String, limit: SearchLimit, multiPV: Int = 1) async -> AsyncStream<AnalysisSnapshot> {
    requestCounter += 1
    let request = requestCounter
    let (stream, continuation) = AsyncStream.makeStream(
      of: AnalysisSnapshot.self, bufferingPolicy: .bufferingNewest(1))

    await waitUntilIdle()
    guard started, request == requestCounter else {
      continuation.finish()
      return stream
    }

    job = Job(fen: fen, continuation: continuation)
    searching = true
    send("setoption name MultiPV value \(max(1, multiPV))")
    send("position fen \(fen)")
    send("go \(limit.uciArguments)")
    return stream
  }

  /// Runs one search to the end and returns the final result, or nil if it was stopped or
  /// replaced by another request before reaching the limit.
  public func evaluate(fen: String, limit: SearchLimit, multiPV: Int = 1) async -> AnalysisSnapshot? {
    var last: AnalysisSnapshot?
    for await snapshot in await analyze(fen: fen, limit: limit, multiPV: multiPV) {
      last = snapshot
    }
    guard let last, last.isFinished, !last.wasStopped, !last.lines.isEmpty else { return nil }
    return last
  }

  /// Stops the running search, if any, and waits until Stockfish has finished it.
  public func stop() async {
    requestCounter += 1
    await waitUntilIdle()
  }

  // MARK: - Engine I/O

  private func waitUntilIdle() async {
    while searching {
      job?.stopRequested = true
      send("stop")
      _ = await waitFor("bestmove")
    }
  }

  private func send(_ command: String) {
    command.withCString { sf_send($0) }
  }

  /// Waits for the next output line starting with `prefix`.
  /// Safe against races because the waiter is registered before the actor can process output.
  private func waitFor(_ prefix: String) async -> String {
    await withCheckedContinuation { continuation in
      waiters.append((prefix, continuation))
    }
  }

  private func handle(_ line: String) {
    if line.hasPrefix("info "), var current = job,
      let info = UCIInfo.parse(line), info.bound == nil,
      let depth = info.depth, let score = info.score, !info.pv.isEmpty
    {
      current.lines[info.multiPV] = EngineLine(multiPV: info.multiPV, depth: depth, score: score, pv: info.pv)
      current.nodesPerSecond = info.nodesPerSecond ?? current.nodesPerSecond
      job = current
      current.continuation.yield(snapshot(of: current, bestMove: nil))
    } else if line.hasPrefix("bestmove") {
      searching = false
      if let finished = job {
        let best = line.split(separator: " ").dropFirst().first.map(String.init) ?? "(none)"
        finished.continuation.yield(snapshot(of: finished, bestMove: best))
        finished.continuation.finish()
        job = nil
      }
    }

    var remaining: [(prefix: String, continuation: CheckedContinuation<String, Never>)] = []
    for waiter in waiters {
      if line.hasPrefix(waiter.prefix) {
        waiter.continuation.resume(returning: line)
      } else {
        remaining.append(waiter)
      }
    }
    waiters = remaining
  }

  private func snapshot(of job: Job, bestMove: String?) -> AnalysisSnapshot {
    AnalysisSnapshot(
      fen: job.fen,
      lines: job.lines.values.sorted { $0.multiPV < $1.multiPV },
      nodesPerSecond: job.nodesPerSecond,
      bestMove: bestMove,
      wasStopped: bestMove != nil && job.stopRequested
    )
  }
}

/// C callback, called on Stockfish's thread for every output line.
private func forwardEngineOutput(_ line: UnsafePointer<CChar>?, _ context: UnsafeMutableRawPointer?) {
  guard let line, let context else { return }
  let relay = Unmanaged<OutputRelay>.fromOpaque(context).takeUnretainedValue()
  relay.continuation.yield(String(cString: line))
}

/// Carries engine output from Stockfish's thread into Swift concurrency.
private final class OutputRelay: Sendable {
  let continuation: AsyncStream<String>.Continuation

  init(continuation: AsyncStream<String>.Continuation) {
    self.continuation = continuation
  }
}
