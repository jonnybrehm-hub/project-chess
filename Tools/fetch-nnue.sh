#!/usr/bin/env bash
# Downloads the NNUE network that matches the bundled Stockfish source into
# App/Resources/Engine/ and verifies it (Stockfish net names start with the
# first 12 hex digits of the file's SHA-256).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HEADER="$ROOT/Packages/StockfishKit/Sources/CStockfish/Stockfish/src/evaluate.h"
NAME="$(grep -o 'nn-[0-9a-f]\{12\}\.nnue' "$HEADER" | head -1)"
DEST_DIR="$ROOT/App/Resources/Engine"
DEST="$DEST_DIR/$NAME"

mkdir -p "$DEST_DIR"
if [ ! -f "$DEST" ]; then
  echo "Downloading $NAME"
  curl -fsSL --retry 3 -o "$DEST" "https://tests.stockfishchess.org/api/nn/$NAME" \
    || curl -fsSL --retry 3 -o "$DEST" "https://github.com/official-stockfish/networks/raw/master/$NAME"
fi

if command -v sha256sum >/dev/null; then
  HASH="$(sha256sum "$DEST" | cut -c1-12)"
else
  HASH="$(shasum -a 256 "$DEST" | cut -c1-12)"
fi
if [ "nn-$HASH.nnue" != "$NAME" ]; then
  echo "Checksum mismatch for $NAME" >&2
  rm -f "$DEST"
  exit 1
fi

echo "NNUE ready: $DEST"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "STOCKFISH_NNUE=$DEST" >> "$GITHUB_ENV"
fi
