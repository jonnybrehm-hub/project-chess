export type NotationStyle = 'german' | 'english';

const german: Record<string, string> = { N: 'S', B: 'L', R: 'T', Q: 'D' };

/** Converts English SAN into the requested style (German: K D T L S). */
export function formatSAN(san: string, style: NotationStyle): string {
  if (style !== 'german') return san;
  // Files are lowercase, so every uppercase letter except K and O is a piece letter.
  return san.replace(/[NBRQ]/g, (letter) => german[letter]);
}

/** SAN without check signs and annotations, castling with letters. */
export function normalizeSAN(san: string): string {
  const text = san.replace(/[+#!?]/g, '');
  if (text === '0-0') return 'O-O';
  if (text === '0-0-0') return 'O-O-O';
  return text;
}

/** "1. e4 e5 2. Nf3" style text; `firstPly` is the ply number of the first move (0 = 1. White). */
export function numberedLine(sans: string[], firstPly: number, style: NotationStyle): string {
  const parts: string[] = [];
  sans.forEach((san, i) => {
    const ply = firstPly + i;
    const number = Math.floor(ply / 2) + 1;
    const shown = formatSAN(san, style);
    if (ply % 2 === 0) parts.push(`${number}. ${shown}`);
    else parts.push(i === 0 ? `${number}… ${shown}` : shown);
  });
  return parts.join(' ');
}
