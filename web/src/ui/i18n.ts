// UI texts: English text is the key. German comes from the iPhone app's Localizable.strings
// (shared wording) plus the web-only strings in de-web.ts.
import appStringsText from '../../../App/Resources/de.lproj/Localizable.strings?raw';
import { formatSAN } from '../core/notation';
import { textFor, type LocalizedText } from '../core/pgn';
import { settings } from '../store/settings';
import { webStrings } from './de-web';

export function parseStrings(text: string): Record<string, string> {
  const result: Record<string, string> = {};
  const unescape = (s: string) => s.replace(/\\n/g, '\n').replace(/\\(.)/g, '$1');
  for (const match of text.matchAll(/^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";/gm)) {
    result[unescape(match[1])] = unescape(match[2]);
  }
  return result;
}

const appStrings = parseStrings(appStringsText);

/** Translates `key`; `%lld` and `%@` are replaced by `args` in order. */
export function t(key: string, ...args: (string | number)[]): string {
  const text = settings.value.language === 'de' ? (webStrings[key] ?? appStrings[key] ?? key) : key;
  let i = 0;
  return text.replace(/%(lld|@)/g, () => String(args[i++] ?? ''));
}

/** Plural: `one` is the key for exactly one ("1 game"), `other` contains %lld. */
export const plural = (n: number, one: string, other: string) => (n === 1 ? t(one) : t(other, n));

export const lang = () => settings.value.language;

/** Text of a lesson or note in the UI language. */
export const local = (text: LocalizedText | undefined) => textFor(text, settings.value.language) ?? '';

/** SAN in the chosen notation. */
export const san = (english: string) => formatSAN(english, settings.value.notation);

export function hasTranslation(key: string) {
  return key in webStrings || key in appStrings;
}
