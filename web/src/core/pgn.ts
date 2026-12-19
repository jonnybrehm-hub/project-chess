// PGN reading: games (main line, clocks) and trees with variations and comments.
// Port of ChessCore/PGN.swift and PGNTree.swift.
import { Position } from './position';

type Token =
  | { type: 'tag'; name: string; value: string }
  | { type: 'comment'; text: string }
  | { type: 'open' }
  | { type: 'close' }
  | { type: 'move'; san: string }
  | { type: 'result'; value: string };

const RESULTS = new Set(['1-0', '0-1', '1/2-1/2', '*']);

/** Strips move numbers and annotation marks; null for tokens that are not moves. */
function moveToken(word: string): string | null {
  let text = word.replace(/^\d+\.+/, '').replace(/^…+/, '');
  text = text.replace(/[!?]+$/, '');
  if (!text || text === 'e.p.' || text === 'ep' || text === '--') return null;
  return text;
}

function tokenize(text: string): Token[] {
  const tokens: Token[] = [];
  let i = 0;
  let atLineStart = true;
  const n = text.length;
  while (i < n) {
    const c = text[i];
    if (c === '\n' || c === '\r') {
      atLineStart = true;
      i++;
      continue;
    }
    const lineStart = atLineStart;
    atLineStart = false;
    if (/\s/.test(c)) {
      i++;
    } else if ((c === '%' && lineStart) || c === ';') {
      while (i < n && text[i] !== '\n' && text[i] !== '\r') i++;
    } else if (c === '[') {
      let j = i + 1;
      while (j < n && /\s/.test(text[j])) j++;
      let name = '';
      while (j < n && !/\s/.test(text[j]) && text[j] !== '"' && text[j] !== ']') name += text[j++];
      while (j < n && text[j] !== '"' && text[j] !== ']') j++;
      let value = '';
      if (text[j] === '"') {
        j++;
        while (j < n && text[j] !== '"') {
          if (text[j] === '\\' && j + 1 < n) j++;
          value += text[j++];
        }
      }
      while (j < n && text[j] !== ']' && text[j] !== '\n') j++;
      if (name) tokens.push({ type: 'tag', name, value });
      i = j + 1;
    } else if (c === '{') {
      let j = i + 1;
      while (j < n && text[j] !== '}') j++;
      const comment = text.slice(i + 1, j).split(/\r?\n/).join(' ').trim();
      if (comment) tokens.push({ type: 'comment', text: comment });
      i = j + 1;
    } else if (c === '(') {
      tokens.push({ type: 'open' });
      i++;
    } else if (c === ')') {
      tokens.push({ type: 'close' });
      i++;
    } else if (c === '$') {
      i++;
      while (i < n && /\d/.test(text[i])) i++;
    } else {
      let j = i;
      while (j < n && !/\s/.test(text[j]) && !'{}()[];$'.includes(text[j])) j++;
      const word = text.slice(i, j);
      i = Math.max(j, i + 1);
      if (RESULTS.has(word)) tokens.push({ type: 'result', value: word });
      else {
        const san = moveToken(word);
        if (san) tokens.push({ type: 'move', san });
      }
    }
  }
  return tokens;
}

/** Splits tokens into games: a tag after move text or a result ends a game. */
function splitGames(text: string): { tags: Record<string, string>; tokens: Token[]; result?: string }[] {
  const games: { tags: Record<string, string>; tokens: Token[]; result?: string }[] = [];
  let tags: Record<string, string> = {};
  let tokens: Token[] = [];
  const finish = (result?: string) => {
    if (Object.keys(tags).length > 0 || tokens.length > 0) games.push({ tags, tokens, result });
    tags = {};
    tokens = [];
  };
  for (const token of tokenize(text)) {
    if (token.type === 'tag') {
      if (tokens.length > 0) finish();
      tags[token.name] = token.value;
    } else if (token.type === 'result') {
      finish(token.value);
    } else {
      tokens.push(token);
    }
  }
  finish();
  return games;
}

function startPosition(tags: Record<string, string>): Position | null {
  return tags.FEN ? Position.fromFEN(tags.FEN) : Position.start();
}

// MARK: - Games

export interface PGNGame {
  tags: Record<string, string>;
  start: Position;
  moves: string[];
  sans: string[];
  /** Remaining clock in seconds after each move, from [%clk h:mm:ss]. */
  clocks: (number | null)[];
  result: string;
  error?: string;
}

/** Seconds from a "[%clk 0:04:53.6]" command inside a comment. */
export function clockSeconds(comment: string): number | null {
  const match = /\[%clk\s+([\d:.]+)\]/.exec(comment);
  if (!match) return null;
  const parts = match[1].split(':');
  if (parts.length < 1 || parts.length > 3) return null;
  let seconds = 0;
  for (const part of parts) {
    const value = Number(part);
    if (!Number.isFinite(value)) return null;
    seconds = seconds * 60 + value;
  }
  return seconds;
}

/** Reads every game in `text`; variations are skipped. */
export function parsePGNGames(text: string): PGNGame[] {
  return splitGames(text).map(({ tags, tokens, result }) => {
    const start = startPosition(tags);
    const game: PGNGame = {
      tags,
      start: start ?? Position.start(),
      moves: [],
      sans: [],
      clocks: [],
      result: result ?? (RESULTS.has(tags.Result ?? '') ? tags.Result : '*'),
    };
    if (!start) {
      game.error = 'Invalid FEN tag';
      return game;
    }
    let position = start;
    let depth = 0;
    for (const token of tokens) {
      if (token.type === 'open') depth++;
      else if (token.type === 'close') depth = Math.max(0, depth - 1);
      else if (depth > 0) continue;
      else if (token.type === 'comment') {
        const clock = clockSeconds(token.text);
        if (clock !== null && game.clocks.length > 0) game.clocks[game.clocks.length - 1] = clock;
      } else if (token.type === 'move') {
        const uci = position.moveFromSAN(token.san);
        const step = uci ? position.play(uci) : null;
        if (!step) {
          game.error = `Illegal move ${token.san} at ply ${game.moves.length + 1}`;
          break;
        }
        game.moves.push(step.played.uci);
        game.sans.push(step.played.san);
        game.clocks.push(null);
        position = step.position;
      }
    }
    return game;
  });
}

// MARK: - Trees

export interface PGNMoveNode {
  uci: string;
  san: string;
  comments: string[];
  /** Continuations; the first is the main line. */
  children: PGNMoveNode[];
}

export interface PGNTree {
  tags: Record<string, string>;
  start: Position;
  startComments: string[];
  moves: PGNMoveNode[];
  error?: string;
}

/** Every line from the start to the end of a variation, main line first. */
export function treeLines(moves: PGNMoveNode[]): PGNMoveNode[][] {
  const result: PGNMoveNode[][] = [];
  const walk = (nodes: PGNMoveNode[], prefix: PGNMoveNode[]) => {
    for (const node of nodes) {
      const line = [...prefix, node];
      if (node.children.length === 0) result.push(line);
      else walk(node.children, line);
    }
  };
  walk(moves, []);
  return result;
}

interface Line {
  /** Node whose children receive the next move. */
  parent: PGNMoveNode;
  /** Last move of this line; a variation is an alternative to it. */
  last: PGNMoveNode | null;
  beforeLast: Position;
  position: Position;
}

function childFor(node: PGNMoveNode, uci: string, san: string): PGNMoveNode {
  const existing = node.children.find((c) => c.uci === uci);
  if (existing) return existing;
  const child: PGNMoveNode = { uci, san, comments: [], children: [] };
  node.children.push(child);
  return child;
}

/** Reads PGN with variations and comments, e.g. opening repertoires and lessons. */
export function parsePGNTrees(text: string): PGNTree[] {
  return splitGames(text).map(({ tags, tokens }) => buildTree(tags, tokens));
}

function buildTree(tags: Record<string, string>, tokens: Token[]): PGNTree {
  const start = startPosition(tags);
  const tree: PGNTree = { tags, start: start ?? Position.start(), startComments: [], moves: [] };
  if (!start) {
    tree.error = 'Invalid FEN tag';
    return tree;
  }
  const root: PGNMoveNode = { uci: '', san: '', comments: [], children: [] };
  let line: Line = { parent: root, last: null, beforeLast: start, position: start };
  const stack: Line[] = [];
  let pending: string[] = [];
  let skipDepth = 0;
  for (const token of tokens) {
    if (skipDepth > 0) {
      if (token.type === 'open') skipDepth++;
      else if (token.type === 'close') {
        skipDepth--;
        if (skipDepth === 0 && stack.length > 0) line = stack.pop()!;
      }
      continue;
    }
    switch (token.type) {
      case 'move': {
        const uci = line.position.moveFromSAN(token.san);
        const step = uci ? line.position.play(uci) : null;
        if (!step) {
          tree.error ??= `Illegal move ${token.san}`;
          // Skip the rest of this variation; in the main line, stop reading.
          if (stack.length === 0) {
            tree.moves = root.children;
            return tree;
          }
          skipDepth = 1;
          continue;
        }
        const node = childFor(line.last ?? line.parent, step.played.uci, step.played.san);
        node.comments.push(...pending);
        pending = [];
        line = { parent: line.last ?? line.parent, last: node, beforeLast: line.position, position: step.position };
        break;
      }
      case 'comment':
        if (line.last) line.last.comments.push(token.text);
        else if (stack.length === 0 && root.children.length === 0) tree.startComments.push(token.text);
        else pending.push(token.text);
        break;
      case 'open':
        stack.push(line);
        if (!line.last) {
          skipDepth = 1;
          continue;
        }
        line = { parent: line.parent, last: null, beforeLast: line.beforeLast, position: line.beforeLast };
        break;
      case 'close':
        pending = [];
        if (stack.length > 0) line = stack.pop()!;
        break;
    }
  }
  tree.moves = root.children;
  return tree;
}

// MARK: - Localized text

/** Text in several languages, e.g. comments "{en: …} {de: …}". The empty code holds text
 * without a language prefix. Same JSON shape as the iPhone app's LocalizedText. */
export interface LocalizedText {
  texts: Record<string, string>;
}

export function textFromComments(comments: string[]): LocalizedText {
  const texts: Record<string, string> = {};
  for (const comment of comments) {
    let language = '';
    let body = comment;
    const prefix = ['en:', 'de:'].find((p) => comment.startsWith(p));
    if (prefix) {
      language = prefix.slice(0, 2);
      body = comment.slice(3);
    }
    const trimmed = body.trim();
    if (!trimmed) continue;
    texts[language] = texts[language] ? `${texts[language]} ${trimmed}` : trimmed;
  }
  return { texts };
}

/** The text for `language`, falling back to text without a language, then English. */
export function textFor(text: LocalizedText | undefined, language: string): string | undefined {
  if (!text) return undefined;
  const t = text.texts;
  return t[language] ?? t[''] ?? t.en ?? Object.values(t)[0];
}

export const isTextEmpty = (text: LocalizedText | undefined) => !text || Object.keys(text.texts).length === 0;

/** `mine` with the texts of `other` added where it has none. */
export const mergeText = (mine: LocalizedText, other: LocalizedText): LocalizedText => ({
  texts: { ...other.texts, ...mine.texts },
});
