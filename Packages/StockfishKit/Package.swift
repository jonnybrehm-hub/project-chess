// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "StockfishKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "StockfishKit", targets: ["StockfishKit"])
  ],
  dependencies: [
    .package(path: "../ChessCore")
  ],
  targets: [
    // Official Stockfish source (git submodule, never edited) plus our C bridge,
    // which replaces Stockfish's main.cpp.
    .target(
      name: "CStockfish",
      path: "Sources/CStockfish",
      exclude: [
        "Stockfish/src/main.cpp",
        "Stockfish/src/Makefile",
        "Stockfish/src/universal",
        "Stockfish/src/incbin/UNLICENCE",
        "Stockfish/scripts",
        "Stockfish/tests",
        "Stockfish/AUTHORS",
        "Stockfish/CITATION.cff",
        "Stockfish/CONTRIBUTING.md",
        "Stockfish/Copying.txt",
        "Stockfish/README.md",
        "Stockfish/Top CPU Contributors.txt",
      ],
      sources: ["bridge", "Stockfish/src"],
      publicHeadersPath: "bridge/include",
      cxxSettings: [
        .define("NDEBUG"),
        .define("IS_64BIT"),
        .define("USE_POPCNT"),
        // arm64 only. Dot-product instructions need an A13 or newer (the owner has an
        // iPhone 13 / A15) or an Apple-silicon Mac (CI).
        .define("USE_NEON", to: "8"),
        .define("USE_NEON_DOTPROD"),
        // The net is bundled as a file and loaded via `setoption name EvalFile`.
        .define("NNUE_EMBEDDING_OFF"),
        // Always optimise: a debug-built engine is far too slow to be useful.
        .unsafeFlags(["-O3", "-march=armv8.2-a+dotprod", "-fconstexpr-steps=500000000", "-w"]),
      ]
    ),
    .target(
      name: "StockfishKit",
      dependencies: ["CStockfish", .product(name: "ChessCore", package: "ChessCore")]
    ),
    .testTarget(name: "StockfishKitTests", dependencies: ["StockfishKit"]),
  ],
  cxxLanguageStandard: .cxx17
)
