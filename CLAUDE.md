# Project Chess

Personal iOS chess trainer, sideloaded onto the owner's iPhone (no App Store).
Goal: help the owner reach **1500 Elo on chess.com**. Every feature must serve that goal.

## Owner setup (drives many decisions)

- **Windows only, no Mac.** Code is written on Windows. GitHub Actions (macOS runner) builds,
  tests and produces an unsigned `.ipa`. The owner installs it with Sideloadly or AltServer.
- **Free Apple ID**: app expires after 7 days (re-sign), max 3 sideloaded apps.
  Consequences: one app target only, no widgets/extensions, no iCloud, no push.
- Device: **iPhone 13 (A15), iOS 18**. Stockfish is built with NEON dot-product instructions (needs A13+).
- Bundle ID `dev.projectchess.trainer` must stay stable so SwiftData survives reinstalls.
- Repo: https://github.com/jonnybrehm-hub/project-chess (public). Commits use the GitHub noreply email.
- UI languages: **German (default) and English**, switchable in Settings.
  German mode uses German piece letters in notation (K D T L S).

## Architecture

```
project.yml            XcodeGen spec. The .xcodeproj is generated on CI, never committed.
App/                   SwiftUI app (iOS 17+, iPhone, portrait)
Packages/ChessCore     Pure Swift. No Apple frameworks. Must build and test on Windows too.
Packages/StockfishKit  Stockfish 19 (git submodule, untouched) + C bridge + Swift actor
Tools/                 Scripts (NNUE download, data builders)
web/                   PC web app (Vite + Preact + TypeScript), deployed to GitHub Pages
.github/workflows/     CI: tests + unsigned IPA artifact
```

- **ChessCore** wraps chesskit-swift (MIT) behind our own types (`Square`, `Side`, `PieceKind`,
  `ColoredPiece`, `ChessMove`, `ChessPosition`). The app never imports ChessKit directly.
  Known chesskit-swift quirks we work around: `Board.move` does not check side to move;
  `Board.state` is wrong for FEN-initialised positions (we compute check/mate ourselves
  in `Attacks.swift`).
- **StockfishKit**: Stockfish source is a submodule at `Packages/StockfishKit/Sources/CStockfish/Stockfish`
  pinned to tag `sf_19`. Never edit it. The bridge (`bridge/stockfish_bridge.cpp`) replaces
  `main.cpp`: it redirects `std::cin`/`std::cout` to in-memory buffers and runs the UCI loop on
  a thread with an 8 MB stack. Built with `NNUE_EMBEDDING_OFF`; the net file
  (`EvalFileDefaultName` in `src/evaluate.h`) is downloaded by `Tools/fetch-nnue.sh` into
  `App/Resources/Engine/` and passed via `setoption name EvalFile`.
  **Stockfish calls `exit()` if `go` is sent without a loaded net** – always verify the file exists first.
  Only one engine instance per process (`StockfishEngine.shared`). Never send `go` while a
  search runs: `StockfishEngine` serialises requests (stop → wait for `bestmove` → new search).
- Engine scores: `EngineScore` is from the side to move; convert with `whitePerspective(sideToMove:)`.
  Win probability uses the lichess formula (`WinProbability.swift`).
- Game review (M2): `GameAnalyzer` (app) evaluates every position (depth `reviewDepth`, MultiPV 2) and
  stores `[PositionEvaluation]` as JSON in `StoredGame`; `GameReport.build` (ChessCore) derives
  classes, accuracy and puzzles from them. Thresholds are expected-score losses (see `GameReview.swift`).
  Engine sharing: the analysis board and Retry mistakes call `GameAnalyzer.shared.hold(_:)` while visible.
- SwiftData: one model `StoredGame` (`gameID` unique). Avoid `#Predicate`/key paths on models
  (MainActor default isolation); fetch and filter in memory.
- Openings: `App/Resources/Openings/openings.tsv` from lichess chess-openings (CC0).
- Opening trainer (M3): `lessons.pgn` (bundled lessons, one PGN game per chapter, tags `Chapter`, `Side`,
  `Group`, `TitleEN/DE`, `IntroEN/DE`, `PlansEN/DE`, `TrapsEN/DE`, `MistakesEN/DE` with points split by ` | `,
  comments `{en: …} {de: …}`). `LessonTests` checks every move is legal, both languages exist and the owner
  has exactly one move per position across chapters. `popularity.tsv` (move counts from the lichess
  database, players 1500–1900, no bullet) is built by `.github/workflows/popularity.yml`; the lichess
  opening explorer needs a token since 2026, so the data is bundled. `OpeningStore` (app) keeps the
  repertoire (`RepertoireBook` per side, keyed by position so transpositions share moves) and FSRS cards
  as JSON in Application Support, not SwiftData. Play-out uses Stockfish MultiPV 5 + `BotPlayer`.

## Web app (PC)

- `web/`: the whole trainer in the browser, for the owner's Windows PC. Hosted on GitHub Pages
  (https://jonnybrehm-hub.github.io/project-chess/), deployed by `.github/workflows/web.yml` on push to main.
- `src/core` ports ChessCore to TypeScript on top of chess.js (move logic) with the same behaviour and
  thresholds (review, FSRS, repertoire, PGN, chess.com). Tests in `web/tests` (Vitest). Keep both ports in step
  when changing chess logic. chess.js `moves({verbose: true})` costs ~1 ms per call: use it only for the board's
  legal moves; `Position.play` uses `new Chess(fen).move()`.
- Board: chessground. Engine: stockfish npm package, "lite single-threaded" build (no COOP/COEP headers needed on
  Pages). Interactive analysis uses one worker (`engine`); game review runs several workers in parallel.
- Data comes from the iPhone app at build time: `scripts/copy-assets.mjs` copies lessons.pgn, openings.tsv,
  popularity.tsv and the icon; German UI texts are read from `App/Resources/de.lproj/Localizable.strings`, plus
  web-only ones in `src/ui/de-web.ts`. `tests/i18n.test.ts` fails if a `t()`/`plural()` text has no German
  translation (mark lookup tables with `// i18n`).
- Storage: IndexedDB (games, reviews), localStorage (settings, repertoire). Nothing leaves the browser except
  requests to the chess.com API.
- Progress file: the iPhone app (`OpeningStore.exportData/importData`) and the web app (`exportBackup/importBackup`)
  exchange the same JSON as the iPhone's `Saved` struct. Dates are Swift's default (seconds since 2001-01-01).
- Local tooling on the owner's PC: Smart App Control blocks native Node add-ons, so package.json overrides rollup
  and esbuild with their WebAssembly builds. esbuild-wasm then needs the RNG warmed up: run local commands with
  `NODE_OPTIONS=--require=<abs path>/web/scripts/prime-rng.cjs` (`scripts/dev-local.cjs` does this for the dev server).

## Conventions

- Swift 6 language mode. App target uses default MainActor isolation.
- User-facing strings: English text as key (`Text("Flip board")`), German translation in
  `App/Resources/de.lproj/Localizable.strings`. Add every new string there. `en.lproj` only needs
  entries whose English text differs from the key. Interpolations become `%lld` / `%@` keys.
  Use `Text(verbatim:)` for chess notation, numbers and names.
- Chess logic and anything testable goes into ChessCore with unit tests.
  Required test areas: move generation (perft), FEN/SAN/UCI, move classification, spaced repetition.
- Keep it simple: smallest change that solves the task, no speculative abstractions.
- Licenses: app is GPLv3 (because of Stockfish). Piece set cburnett (GPLv2+, Colin M.L. Burnett).
  Credit third-party assets in `README.md`.
- Never commit personal data (chess.com username, games). They live only on the phone.

## Build & test

- **No local Swift**: Windows Smart App Control blocks the (unsigned) Swift toolchain on the owner's PC,
  and turning it off is irreversible. All compiling and testing happens on CI. Read library sources
  carefully before using an API; there is no compiler to catch mistakes until CI runs.
- Repo paths are long on this PC: git needs `core.longpaths true` (set in the repo config).
- CI (`.github/workflows/ios.yml`): ChessCore + StockfishKit tests on macOS, then
  `xcodegen generate` and an unsigned Release build packaged as `ProjectChess.ipa` (artifact).
  Runs on `macos-26-intel`: arm64 runners (`macos-26`) timed out in the queue in Dec 2026.
  So the macOS test build of Stockfish is generic (no NEON); NEON flags apply to iOS only.
- Download the IPA: `gh run download --name ProjectChess-ipa`

## Milestones

1. Foundation: CI pipeline, board UI (drag, tap, flip, sounds), Stockfish analysis of any position. ✓
2. chess.com import + PGN paste, game list, full game review, classification, Retry mistakes. ✓
3. Openings: repertoire builder, Learn lessons (de/en), Practice (FSRS), Repertoire check. ← current
4. Bots 400–2200 (Maia-3 via Core ML + Stockfish), options, results, Play-out mode.
5. Road to 1500 dashboard, daily plan, polish, README with sideloading steps.

## Open items from the owner

- chess.com username: entered in the app (Settings), never in the repo. Repertoire chosen in M3: London (White), Pirc (vs 1.e4), King's Indian (vs 1.d4); editable in the app.
