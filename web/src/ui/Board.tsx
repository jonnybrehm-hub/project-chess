// The chess board: chessground (lichess, GPL-3.0) with cburnett pieces, drag and click moves,
// a promotion picker and optional badges (review classifications) on squares.
import { Chessground } from 'chessground';
import type { Api } from 'chessground/api';
import type { Config } from 'chessground/config';
import type { DrawShape } from 'chessground/draw';
import type { Key } from 'chessground/types';
import { useEffect, useRef, useState } from 'preact/hooks';
import { Position } from '../core/position';
import { fileOf, letterOfKind, promotionChoices, rankOf, type Side } from '../core/types';
import { boardPalettes, settings } from '../store/settings';

export type { DrawShape };

export interface BoardMark {
  square: string;
  color: string;
  label: string;
}

export interface BoardProps {
  fen: string;
  orientation: Side;
  lastMove?: [string, string];
  /** The side the user may move; undefined makes the board view-only. */
  movable?: Side;
  dests?: Map<string, string[]>;
  onMove?: (uci: string) => void;
  shapes?: DrawShape[];
  marks?: BoardMark[];
}

const sideOfFEN = (fen: string): Side => (fen.split(' ')[1] === 'b' ? 'black' : 'white');

export function Board(props: BoardProps) {
  const element = useRef<HTMLDivElement>(null);
  const api = useRef<Api | null>(null);
  const propsRef = useRef(props);
  propsRef.current = props;
  const [promotion, setPromotion] = useState<{ from: string; to: string; side: Side } | null>(null);

  const config = (p: BoardProps): Config => ({
    fen: p.fen.split(' ')[0],
    orientation: p.orientation,
    turnColor: sideOfFEN(p.fen),
    lastMove: p.lastMove as Key[] | undefined,
    check: p.fen ? Position.fromFEN(p.fen)?.isInCheck ?? false : false,
    coordinates: settings.value.showCoordinates,
    movable: {
      color: p.movable,
      dests: (p.movable ? p.dests : undefined) as Map<Key, Key[]> | undefined ?? new Map(),
    },
    drawable: { autoShapes: p.shapes ?? [] },
  });

  useEffect(() => {
    const el = element.current!;
    api.current = Chessground(el, {
      ...config(propsRef.current),
      animation: { enabled: true, duration: 160 },
      highlight: { lastMove: true, check: true },
      premovable: { enabled: false },
      draggable: { enabled: true, showGhost: true },
      drawable: { enabled: true, eraseOnClick: true, autoShapes: propsRef.current.shapes ?? [] },
      movable: {
        ...config(propsRef.current).movable,
        free: false,
        showDests: true,
        events: {
          after: (orig, dest) => {
            const p = propsRef.current;
            const position = Position.fromFEN(p.fen);
            if (position?.isPromotion(orig, dest)) setPromotion({ from: orig, to: dest, side: position.sideToMove });
            else p.onMove?.(orig + dest);
          },
        },
      },
    });
    const observer = new ResizeObserver(() => api.current?.redrawAll());
    observer.observe(el);
    return () => {
      observer.disconnect();
      api.current?.destroy();
      api.current = null;
    };
  }, []);

  useEffect(() => {
    api.current?.set(config(props));
  });

  const choose = (letter: string | null) => {
    const pending = promotion;
    setPromotion(null);
    if (pending && letter) propsRef.current.onMove?.(pending.from + pending.to + letter);
    else api.current?.set(config(propsRef.current));
  };

  const palette = boardPalettes[settings.value.boardColors];
  const place = (square: string) => {
    const file = props.orientation === 'white' ? fileOf(square) : 7 - fileOf(square);
    const row = props.orientation === 'white' ? 7 - rankOf(square) : rankOf(square);
    return { left: `${file * 12.5}%`, top: `${row * 12.5}%` };
  };

  return (
    <div class="board" style={{ '--light': palette.light, '--dark': palette.dark }}>
      <div ref={element} class="board-cg" />
      {props.marks?.map((mark) => (
        <div class="board-mark-cell" style={place(mark.square)} key={mark.square}>
          <span class="board-mark" style={{ background: mark.color }}>
            {mark.label}
          </span>
        </div>
      ))}
      {promotion && (
        <div class="promotion" onClick={() => choose(null)}>
          <div class="promotion-choices cg-wrap">
            {promotionChoices.map((kind) => (
              <button
                type="button"
                key={kind}
                onClick={(e) => {
                  e.stopPropagation();
                  choose(letterOfKind[kind]);
                }}
              >
                <piece class={`${kind} ${promotion.side}`} />
              </button>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

declare module 'preact' {
  namespace JSX {
    interface IntrinsicElements {
      piece: { class?: string };
    }
  }
}
