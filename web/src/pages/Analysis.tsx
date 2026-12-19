// Analysis board: play or browse moves, Stockfish lines, FEN and PGN input.
import { signal } from '@preact/signals';
import { useEffect, useMemo, useState } from 'preact/hooks';
import { whitePerspective } from '../core/engineScore';
import { displayScore } from '../core/engineScore';
import { GameLine } from '../core/gameLine';
import { numberedLine } from '../core/notation';
import { parsePGNGames } from '../core/pgn';
import { Position } from '../core/position';
import { opposite, type Side } from '../core/types';
import { engine, type Snapshot } from '../engine/stockfish';
import { settings } from '../store/settings';
import { Board, type DrawShape } from '../ui/Board';
import { copyText, Dialog, EvalBar, MoveList, navigate, NavButtons, statusText, useKeys } from '../ui/components';
import { t } from '../ui/i18n';
import { playMoveSound } from '../ui/sound';

const analysisLine = signal(new GameLine());
const analysisOrientation = signal<Side>('white');
const engineOn = signal(true);

/** Opens the analysis board with a line, e.g. from a game review or a play-out. */
export function openInAnalysis(start: Position, moves: string[], index?: number, orientation: Side = 'white') {
  const line = GameLine.fromMoves(start, moves);
  analysisLine.value = index === undefined ? line : line.go(index);
  analysisOrientation.value = orientation;
  navigate('/analysis');
}

/** "1. e4 e5 …" PGN of a line (with FEN tags if it does not start from the start position). */
export function linePGN(line: GameLine): string {
  const tags = line.start.isStandardStart ? '' : `[SetUp "1"]\n[FEN "${line.start.fen}"]\n\n`;
  const firstPly = (line.start.fullmoveNumber - 1) * 2 + (line.start.sideToMove === 'black' ? 1 : 0);
  return tags + numberedLine(line.moves.map((m) => m.san), firstPly, 'english').replace(/…/g, '...') + ' *';
}

export function AnalysisPage() {
  const line = analysisLine.value;
  const orientation = analysisOrientation.value;
  const position = line.current;
  const status = line.status;
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [dialog, setDialog] = useState<'fen' | 'pgn' | null>(null);
  const s = settings.value;

  useEffect(() => {
    setSnapshot(null);
    if (!engineOn.value || status.type !== 'ongoing') return;
    engine
      .evaluate(position.fen, { depth: s.engineDepth, movetime: s.engineSeconds * 1000 }, s.engineLines, setSnapshot)
      .then((final) => final && setSnapshot(final))
      .catch(() => undefined);
    return () => engine.stop();
  }, [position.fen, engineOn.value, s.engineDepth, s.engineSeconds, s.engineLines, status.type]);

  const dests = useMemo(() => position.dests(), [position.fen]);
  const go = (index: number) => (analysisLine.value = line.go(index));
  useKeys({
    ArrowLeft: () => go(line.index - 1),
    ArrowRight: () => go(line.index + 1),
    ArrowUp: () => go(0),
    ArrowDown: () => go(line.moves.length),
    f: () => (analysisOrientation.value = opposite(orientation)),
  });

  const play = (uci: string) => {
    const result = line.play(uci);
    if (!result) return;
    analysisLine.value = result.line;
    playMoveSound(result.played, result.line.status);
  };

  const top = snapshot?.lines[0];
  const whiteScore = top ? whitePerspective(top.score, position.sideToMove) : undefined;
  const shapes: DrawShape[] = [];
  if (s.showBestMoveArrow && top?.pv[0]) shapes.push({ orig: top.pv[0].slice(0, 2) as never, dest: top.pv[0].slice(2, 4) as never, brush: 'paleBlue' });
  const last = line.lastMove;
  const firstPly = (line.start.fullmoveNumber - 1) * 2 + (line.start.sideToMove === 'black' ? 1 : 0);

  return (
    <div class="board-page">
      <div class="board-column">
        <div class="board-with-bar">
          <EvalBar score={engineOn.value ? whiteScore : undefined} orientation={orientation} />
          <Board
            fen={position.fen}
            orientation={orientation}
            lastMove={last ? [last.from, last.to] : undefined}
            movable={position.sideToMove}
            dests={dests}
            onMove={play}
            shapes={shapes}
          />
        </div>
        <NavButtons index={line.index} count={line.moves.length} onGo={go}>
          <button type="button" title={t('Flip board')} onClick={() => (analysisOrientation.value = opposite(orientation))}>⇅</button>
        </NavButtons>
      </div>
      <div class="side-panel">
        <div class="panel-header">
          <h1>{t('Analysis')}</h1>
          <label class="toggle">
            <input type="checkbox" checked={engineOn.value} onChange={(e) => (engineOn.value = e.currentTarget.checked)} />
            {t('Engine')}
          </label>
        </div>
        <div class="engine-box">
          {statusText(status) ? (
            <p class="status">{statusText(status)}</p>
          ) : !engineOn.value ? null : engine.state.value === 'failed' ? (
            <p class="status warning">{t('Engine unavailable')}</p>
          ) : !snapshot ? (
            <p class="muted">{t('Engine starting…')}</p>
          ) : (
            <>
              <div class="engine-meta muted">
                {t('Depth %lld', snapshot.depth)}
                {snapshot.nps ? ` · ${Math.round(snapshot.nps / 1000)} kN/s` : ''}
              </div>
              {snapshot.lines.map((engineLine) => {
                const sans = position.sanLine(engineLine.pv, 10);
                return (
                  <button type="button" class="engine-line" key={engineLine.multiPV} onClick={() => engineLine.pv[0] && play(engineLine.pv[0])}>
                    <span class="score">{displayScore(whitePerspective(engineLine.score, position.sideToMove))}</span>
                    <span class="pv">{numberedLine(sans, firstPly + line.index, s.notation)}</span>
                  </button>
                );
              })}
            </>
          )}
        </div>
        <p class="muted small">{position.sideToMove === 'white' ? t('White to move') : t('Black to move')}</p>
        <MoveList moves={line.moves} firstPly={firstPly} index={line.index} onSelect={go} />
        <div class="button-row wrap">
          <button type="button" onClick={() => (analysisLine.value = new GameLine())}>{t('New board')}</button>
          <button type="button" onClick={() => setDialog('fen')}>{t('Set up from FEN')}</button>
          <button type="button" onClick={() => setDialog('pgn')}>{t('Paste PGN')}</button>
          <button type="button" onClick={() => copyText(position.fen)}>{t('Copy FEN')}</button>
          <button type="button" onClick={() => copyText(linePGN(line))}>{t('Copy PGN')}</button>
        </div>
      </div>
      {dialog === 'fen' && <FenDialog onClose={() => setDialog(null)} />}
      {dialog === 'pgn' && <PgnDialog onClose={() => setDialog(null)} />}
    </div>
  );
}

function FenDialog({ onClose }: { onClose: () => void }) {
  const [text, setText] = useState('');
  const [error, setError] = useState(false);
  const load = () => {
    const position = Position.fromFEN(text);
    if (!position) return setError(true);
    analysisLine.value = new GameLine(position);
    onClose();
  };
  return (
    <Dialog title={t('Set up from FEN')} onClose={onClose}>
      <input class="text-input" placeholder={t('Paste a FEN')} value={text} onInput={(e) => setText(e.currentTarget.value)} autoFocus />
      {error && <p class="warning">{t('Invalid FEN')}</p>}
      <div class="button-row end">
        <button type="button" onClick={onClose}>{t('Cancel')}</button>
        <button type="button" class="primary" onClick={load}>{t('Load')}</button>
      </div>
    </Dialog>
  );
}

function PgnDialog({ onClose }: { onClose: () => void }) {
  const [text, setText] = useState('');
  const [error, setError] = useState(false);
  const load = () => {
    const game = parsePGNGames(text).find((g) => g.moves.length > 0);
    if (!game) return setError(true);
    analysisLine.value = GameLine.fromMoves(game.start, game.moves).go(0);
    onClose();
  };
  return (
    <Dialog title={t('Paste PGN')} onClose={onClose} wide>
      <textarea class="text-area" placeholder={t('Paste one or more games in PGN format.')} value={text} onInput={(e) => setText(e.currentTarget.value)} autoFocus />
      {error && <p class="warning">{t('No games found in the text.')}</p>}
      <div class="button-row end">
        <button type="button" onClick={onClose}>{t('Cancel')}</button>
        <button type="button" class="primary" onClick={load}>{t('Load')}</button>
      </div>
    </Dialog>
  );
}
