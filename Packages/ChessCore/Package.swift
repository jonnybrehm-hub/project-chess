// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "ChessCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "ChessCore", targets: ["ChessCore"])
  ],
  dependencies: [
    .package(url: "https://github.com/chesskit-studio/chesskit-swift.git", exact: "0.17.0")
  ],
  targets: [
    .target(
      name: "ChessCore",
      dependencies: [.product(name: "ChessKit", package: "chesskit-swift")]
    ),
    .testTarget(name: "ChessCoreTests", dependencies: ["ChessCore"]),
  ]
)
