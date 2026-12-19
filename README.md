# Project Chess

A personal iOS chess trainer with the goal of reaching 1500 on chess.com:
game analysis with on-device Stockfish, human-like bots, an opening trainer
with spaced repetition and a "Road to 1500" dashboard. Built for sideloading,
not for the App Store.

Status: **Milestone 3** – opening trainer: guided lessons (London System, Pirc,
King's Indian; German and English), Practice with spaced repetition (FSRS) and
opponent replies weighted by what club players really play, Play on against a bot,
repertoire builder with PGN import and move tree, and a repertoire check of your games.
Milestone 2: chess.com import, game review, "Retry mistakes". Milestone 1: analysis
board with Stockfish 19.

## Use it on your PC (web app)

The same trainer runs in the browser: analysis board, chess.com import, game review,
Retry mistakes and the whole opening trainer, with Stockfish running locally in the browser.
Open **https://jonnybrehm-hub.github.io/project-chess/** in Edge or Chrome. To get it as its own
window with a Start-menu entry: Edge → **⋯ → Apps → Install this site as an app**
(Chrome: **⋮ → Cast, save and share → Install page as app**). It also works offline after the
first visit.

Games, reviews and your repertoire stay in that browser. To move your repertoire and
practice progress between PC and iPhone, use **Openings → Progress file**: export on one device,
move the file (OneDrive, email) and import it on the other. Importing replaces the progress there.

## Install on your iPhone (Windows PC, free Apple ID)

The app is built in the cloud (GitHub Actions) as an unsigned `ProjectChess.ipa`.
Sideloadly signs it with your Apple ID and installs it.

One-time setup:

1. Install **iTunes** and **iCloud** from apple.com (the downloads from Apple's
   website, not the Microsoft Store versions). Sideloadly needs their drivers.
2. Install **Sideloadly** from sideloadly.io.
3. Connect the iPhone by USB and tap **Trust** on the phone.

Each install or update:

1. Download the latest build (needs the GitHub CLI and `gh auth login` once):

   ```powershell
   gh run download --repo <your-user>/project-chess --name ProjectChess-ipa
   ```

   Or open the repo on github.com → **Actions** → latest green run → **Artifacts** → `ProjectChess-ipa`.
2. Open Sideloadly, drag `ProjectChess.ipa` into it, enter your Apple ID and click **Start**.
   Leave "change bundle ID" off, otherwise your data is lost on updates.
3. First time only, on the iPhone:
   - **Settings → General → VPN & Device Management** → tap your Apple ID → **Trust**.
   - **Settings → Privacy & Security → Developer Mode** → on, then restart.

With a free Apple ID the app stops opening after **7 days**. Install it again the
same way (your data stays), or let Sideloadly refresh it automatically over Wi-Fi.
Free Apple IDs allow at most 3 sideloaded apps at a time.

AltStore (altstore.io, with AltServer for Windows) is an alternative to Sideloadly.
The full guide, including automatic refresh, follows with milestone 5.

## Development

See [CLAUDE.md](CLAUDE.md) for architecture and conventions.

- `project.yml` – XcodeGen spec; the Xcode project is generated on CI.
- `Packages/ChessCore` – chess logic and tests.
- `Packages/StockfishKit` – Stockfish 19 (git submodule) with a small C bridge.
- `.github/workflows/ios.yml` – runs all tests and builds the IPA.
- `web/` – the PC web app (Vite, Preact, TypeScript); `.github/workflows/web.yml` tests it
  and deploys it to GitHub Pages on every push to `main`.
- `Tools/build-popularity.py` + `.github/workflows/popularity.yml` – builds the bundled
  move popularity table from the lichess game database (run by hand on GitHub Actions).

Clone with submodules: `git clone --recurse-submodules <repo>`.

## Credits and licenses

This app is licensed under the **GNU GPL v3** (see [LICENSE](LICENSE)), because it
includes Stockfish.

- [Stockfish](https://stockfishchess.org) – GPLv3
- [chesskit-swift](https://github.com/chesskit-studio/chesskit-swift) – MIT
- Chess pieces "cburnett" by Colin M.L. Burnett – GPLv2+ (via lichess.org)
- Opening names: [lichess chess-openings](https://github.com/lichess-org/chess-openings) – CC0
- Accuracy formula after lichess.org (AGPL; formula only, no code copied)
- Move popularity: built from the [lichess open database](https://database.lichess.org) – CC0
- Spaced repetition: [FSRS-5](https://github.com/open-spaced-repetition) algorithm and default weights – MIT
- Opening lessons (`lessons.pgn`): written for this app

Web app only:

- [stockfish.js](https://github.com/nmrugg/stockfish.js) (Stockfish 19 compiled to WebAssembly) – GPLv3
- [chessground](https://github.com/lichess-org/chessground) – GPLv3
- [chess.js](https://github.com/jhlywa/chess.js) – BSD-2-Clause
- [Preact](https://preactjs.com) and @preact/signals – MIT
