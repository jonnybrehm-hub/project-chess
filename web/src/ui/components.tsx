// Shared UI pieces: evaluation bar, move list, navigation, classification badges, dialogs.
import { signal } from '@preact/signals';
import type { ComponentChildren } from 'preact';
import { useEffect, useRef } from 'preact/hooks';
import { displayScore, expectedScore, type EngineScore } from '../core/engineScore';
import type { MoveClass } from '../core/review';
import type { GameStatus, PlayedMove, Side } from '../core/types';
import { lang, san, t } from './i18n';

// MARK: - Routing (hash based, works on GitHub Pages)

export const route = signal(location.hash.slice(1) || '/openings');
addEventListener('hashchange', () => (route.value = location.hash.slice(1) || '/openings'));
export const navigate = (path: string) => (location.hash = path);

// MARK: - Classification style (same colors as the iPhone app)

export const classColor: Record<MoveClass, string> = {
  brilliant: '#1baca6',
  great: '#5c8bb0',
  best: '#81b64c',
  excellent: '#96bc4b',
  good: '#95b776',
  book: '#a88865',
  forced: '#97a1a8',
  inaccuracy: '#f7c631',
  mistake: '#ffa459',
  miss: '#ff7769',
  blunder: '#fa412d',
};

export const classSymbol: Record<MoveClass, string> = {
  brilliant: '!!',
  great: '!',
  best: '★',
  excellent: '👍',
  good: '✓',
  book: '📖',
  forced: '→',
  inaccuracy: '?!',
  mistake: '?',
  miss: '✕',
  blunder: '??',
};

const classTitles: Record<MoveClass, string> = { // i18n
  brilliant: 'Brilliant',
  great: 'Great move',
  best: 'Best move',
  excellent: 'Excellent',
  good: 'Good',
  book: 'Book move',
  forced: 'Forced',
  inaccuracy: 'Inaccuracy',
  mistake: 'Mistake',
  miss: 'Miss',
  blunder: 'Blunder',
};

export const classTitle = (c: MoveClass) => t(classTitles[c]);

export function ClassBadge({ c, size = 18 }: { c: MoveClass; size?: number }) {
  return (
    <span
      class="class-badge"
      title={classTitle(c)}
      style={{ background: classColor[c], width: size, height: size, fontSize: size * 0.5 }}
    >
      {classSymbol[c]}
    </span>
  );
}

// MARK: - Status texts

export function statusText(status: GameStatus): string | null {
  switch (status.type) {
    case 'checkmate':
      return status.winner === 'white' ? t('Checkmate – White wins') : t('Checkmate – Black wins');
    case 'stalemate':
      return t('Stalemate – draw');
    case 'insufficientMaterial':
      return t('Draw by insufficient material');
    case 'fiftyMoveRule':
      return t('Draw by fifty-move rule');
    case 'threefoldRepetition':
      return t('Draw by repetition');
    default:
      return null;
  }
}

// MARK: - Evaluation bar

/** Vertical bar with White's winning chances; `score` is from White's point of view. */
export function EvalBar({ score, orientation }: { score?: EngineScore; orientation: Side }) {
  const white = score ? expectedScore(score) : 0.5;
  const percent = Math.round(white * 1000) / 10;
  return (
    <div class={`eval-bar ${orientation === 'black' ? 'flipped' : ''}`} title={score ? displayScore(score) : ''}>
      <div class="eval-white" style={{ height: `${percent}%` }} />
      <span class={`eval-text ${white >= 0.5 ? 'low' : 'high'}`}>{score ? displayScore(score).replace('+', '') : ''}</span>
    </div>
  );
}

// MARK: - Move list

export function MoveList(props: {
  moves: PlayedMove[];
  /** Ply number of the first move: 0 if White moves first from move 1. */
  firstPly?: number;
  index: number;
  onSelect: (index: number) => void;
  badge?: (moveIndex: number) => MoveClass | undefined;
}) {
  const container = useRef<HTMLDivElement>(null);
  useEffect(() => {
    container.current?.querySelector('.current')?.scrollIntoView({ block: 'nearest' });
  }, [props.index]);
  const firstPly = props.firstPly ?? 0;
  if (props.moves.length === 0) return <div class="move-list empty">{t('No moves yet')}</div>;
  const rows: ComponentChildren[] = [];
  const cell = (i: number) => {
    const move = props.moves[i];
    if (!move) return <span class="move-cell" />;
    const c = props.badge?.(i);
    return (
      <button type="button" class={`move-cell ${props.index === i + 1 ? 'current' : ''}`} onClick={() => props.onSelect(i + 1)}>
        {san(move.san)}
        {c && c !== 'best' && c !== 'excellent' && c !== 'good' && c !== 'book' && c !== 'forced' && <ClassBadge c={c} size={15} />}
      </button>
    );
  };
  const startsWithBlack = firstPly % 2 === 1;
  let i = 0;
  let number = Math.floor(firstPly / 2) + 1;
  if (startsWithBlack) {
    rows.push(
      <div class="move-row" key="first">
        <span class="move-number">{number}.</span>
        <span class="move-cell">…</span>
        {cell(0)}
      </div>,
    );
    i = 1;
    number++;
  }
  for (; i < props.moves.length; i += 2, number++) {
    rows.push(
      <div class="move-row" key={i}>
        <span class="move-number">{number}.</span>
        {cell(i)}
        {cell(i + 1)}
      </div>,
    );
  }
  return (
    <div class="move-list" ref={container}>
      {rows}
    </div>
  );
}

// MARK: - Navigation

export function NavButtons({ index, count, onGo, children }: { index: number; count: number; onGo: (i: number) => void; children?: ComponentChildren }) {
  return (
    <div class="nav-buttons">
      <button type="button" title={t('Start')} disabled={index === 0} onClick={() => onGo(0)}>⏮</button>
      <button type="button" title={t('Back')} disabled={index === 0} onClick={() => onGo(index - 1)}>◀</button>
      <button type="button" title={t('Forward')} disabled={index >= count} onClick={() => onGo(index + 1)}>▶</button>
      <button type="button" title={t('End')} disabled={index >= count} onClick={() => onGo(count)}>⏭</button>
      {children}
    </div>
  );
}

/** Arrow keys browse moves; F flips the board. Ignored while typing. */
export function useKeys(handlers: Record<string, () => void>) {
  const ref = useRef(handlers);
  ref.current = handlers;
  useEffect(() => {
    const listener = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement;
      if (target.closest('input, textarea, select') || event.ctrlKey || event.metaKey || event.altKey) return;
      const handler = ref.current[event.key];
      if (handler) {
        event.preventDefault();
        handler();
      }
    };
    addEventListener('keydown', listener);
    return () => removeEventListener('keydown', listener);
  }, []);
}

// MARK: - Dialogs

export function Dialog(props: { title: string; onClose: () => void; children: ComponentChildren; wide?: boolean }) {
  useEffect(() => {
    const listener = (e: KeyboardEvent) => e.key === 'Escape' && props.onClose();
    addEventListener('keydown', listener);
    return () => removeEventListener('keydown', listener);
  }, [props.onClose]);
  return (
    <div class="dialog-backdrop" onClick={props.onClose}>
      <div class={`dialog ${props.wide ? 'wide' : ''}`} onClick={(e) => e.stopPropagation()} role="dialog" aria-label={props.title}>
        <div class="dialog-header">
          <h2>{props.title}</h2>
          <button type="button" class="icon-button" title={t('Close')} onClick={props.onClose}>✕</button>
        </div>
        {props.children}
      </div>
    </div>
  );
}

export function Section(props: { title?: string; footer?: string; children: ComponentChildren; class?: string }) {
  return (
    <section class={`card ${props.class ?? ''}`}>
      {props.title && <h3>{props.title}</h3>}
      {props.children}
      {props.footer && <p class="footer">{props.footer}</p>}
    </section>
  );
}

export function Empty(props: { title: string; text?: string; children?: ComponentChildren }) {
  return (
    <div class="empty-state">
      <h2>{props.title}</h2>
      {props.text && <p>{props.text}</p>}
      {props.children}
    </div>
  );
}

export const percent = (value: number) => `${Math.round(value * 100)} %`;

export function formatDate(ms: number) {
  return new Date(ms).toLocaleDateString(lang() === 'de' ? 'de-DE' : 'en-GB', { year: 'numeric', month: 'short', day: 'numeric' });
}

export async function copyText(text: string) {
  try {
    await navigator.clipboard.writeText(text);
    toast(t('Copied'));
  } catch {
    // Clipboard blocked: nothing to do.
  }
}

export const toastText = signal<string | null>(null);
let toastTimer = 0;
export function toast(text: string) {
  toastText.value = text;
  clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => (toastText.value = null), 2500);
}
