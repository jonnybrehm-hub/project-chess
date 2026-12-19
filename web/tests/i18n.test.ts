// Every UI text passed to t() or plural() needs a German translation, either in the iPhone app's
// Localizable.strings or in src/ui/de-web.ts. Keys stored in lookup tables are marked with
// `// i18n` on the table's line so they are checked too.
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { parseStrings } from '../src/ui/i18n';
import { webStrings } from '../src/ui/de-web';

const root = join(__dirname, '..');
const appStrings = parseStrings(readFileSync(join(root, '../App/Resources/de.lproj/Localizable.strings'), 'utf8'));

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return entry.name === 'core' ? [] : sourceFiles(path);
    return /\.tsx?$/.test(entry.name) ? [path] : [];
  });
}

const literal = String.raw`'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"`;
const unescape = (s: string) => s.replace(/\\(.)/g, '$1');

export function usedKeys(): Map<string, string> {
  const keys = new Map<string, string>();
  for (const file of sourceFiles(join(root, 'src'))) {
    const text = readFileSync(file, 'utf8');
    const name = file.slice(root.length + 1);
    const add = (m: RegExpMatchArray, from = 1) => {
      const value = m[from] ?? m[from + 1];
      if (value !== undefined) keys.set(unescape(value), name);
    };
    for (const m of text.matchAll(new RegExp(String.raw`\bt\(\s*(?:${literal})`, 'g'))) add(m);
    for (const m of text.matchAll(new RegExp(String.raw`\bplural\([^,]+,\s*(?:${literal}),\s*(?:${literal})`, 'g'))) {
      add(m, 1);
      add(m, 3);
    }
    // Lookup tables: `const hints: Record<…> = { // i18n` up to the closing `};`.
    for (const block of text.matchAll(/\/\/ i18n\n([\s\S]*?)\n\};/g)) {
      for (const m of block[1].matchAll(new RegExp(String.raw`:\s*\[?\s*(?:${literal})(?:,\s*(?:${literal}))?`, 'g'))) {
        add(m, 1);
        add(m, 3);
      }
    }
  }
  return keys;
}

describe('German translations', () => {
  it('exist for every UI text', () => {
    const missing = [...usedKeys()].filter(([key]) => !(key in webStrings) && !(key in appStrings)).map(([key, file]) => `${file}: ${key}`);
    expect(missing).toEqual([]);
  });

  it('keep the placeholders of the English text', () => {
    const placeholders = (s: string) => (s.match(/%(lld|@)/g) ?? []).join(',');
    const wrong = Object.entries(webStrings).filter(([en, de]) => placeholders(en) !== placeholders(de));
    expect(wrong).toEqual([]);
  });
});
