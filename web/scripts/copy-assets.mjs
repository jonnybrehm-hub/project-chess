// Copies the opening data shared with the iPhone app and the Stockfish engine into public/.
import { copyFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const copies = [
  ['../App/Resources/Openings/lessons.pgn', 'public/data/lessons.pgn'],
  ['../App/Resources/Openings/openings.tsv', 'public/data/openings.tsv'],
  ['../App/Resources/Openings/popularity.tsv', 'public/data/popularity.tsv'],
  ['../App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png', 'public/icon.png'],
  ['node_modules/stockfish/bin/stockfish-19-lite-single.js', 'public/stockfish/stockfish.js'],
  ['node_modules/stockfish/bin/stockfish-19-lite-single.wasm', 'public/stockfish/stockfish.wasm'],
  ['node_modules/stockfish/Copying.txt', 'public/stockfish/Copying.txt'],
];
for (const [from, to] of copies) {
  mkdirSync(dirname(join(root, to)), { recursive: true });
  copyFileSync(join(root, from), join(root, to));
}
console.log(`Copied ${copies.length} files into public/`);
