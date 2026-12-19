// Play on: keep playing the middlegame after a line against a bot at a chosen strength.
import { useEffect, useMemo, useRef, useState } from 'preact/hooks';
import { GameLine } from '../core/gameLine';
import { Position } from '../core/position';
import { botPick } from '../core/repertoire';
import { engine } from '../engine/stockfish';
import { settings, updateSettings } from '../store/settings';
import { Board } from '../ui/Board';
import { MoveList, navigate } from '../ui/components';
import { t } from '../ui/i18n';
import { playMoveSound } from '../ui/sound';
import { openInAnalysis } from './Analysis';
import { playOutRequest } from './openingsShared';

const LEVELS = [800, 1000, 1200, 1400, 1500, 1600, 1800, 2000, 2200];

export function PlayOutPage() {
  const request = playOutRequest.value ?? { moves: [], side: 'white' as const };
  const startLine = useMemo(() => GameLine.fromMoves(Position.start(), request.moves), [request]);
  const [line, setLine] = useState(startLine);
  const [thinking, setThinking] = useState(false);
  const [botFailed, setBotFailed] = useState(false);
  const generation = useRef(0);
  const side = request.side;
  const elo = settings.value.playOutElo;
  const position = line.current;
  const status = line.status;
  const atEnd = line.index === line.moves.length;

  useEffect(() => {
    const gen = ++generation.current;
    if (!atEnd || status.type !== 'ongoing' || position.sideToMove === side) return;
    setThinking(true);
    setBotFailed(false);
    const timer = setTimeout(async () => {
      const snapshot = await engine.evaluate(position.fen, { depth: 12, movetime: 1500 }, 5).catch(() => null);
      if (gen !== generation.current) return;
      setThinking(false);
      const candidates = (snapshot?.lines ?? []).filter((l) => l.pv[0]).map((l) => ({ uci: l.pv[0], score: l.score }));
      const uci = botPick(candidates, settings.value.playOutElo, Math.random);
      const result = uci ? line.play(uci) : null;
      if (!result) return setBotFailed(true);
      playMoveSound(result.played, result.line.status);
      setLine(result.line);
    }, 400);
    return () => {
      clearTimeout(timer);
      engine.stop();
    };
  }, [line]);

  const move = (uci: string) => {
    const result = line.play(uci);
    if (!result) return;
    playMoveSound(result.played, result.line.status);
    setLine(result.line);
  };

  const takeBack = () => {
    let target = line.truncated();
    do target = target.go(target.index - 1).truncated();
    while (target.index > startLine.moves.length && target.current.sideToMove !== side);
    setLine(target.index < startLine.moves.length ? startLine : target);
  };

  const statusLine =
    status.type === 'checkmate'
      ? status.winner === side
        ? t('Checkmate – you win!')
        : t('Checkmate – the bot wins.')
      : status.type === 'stalemate'
        ? t('Stalemate – draw.')
        : status.type !== 'ongoing'
          ? t('Draw.')
          : botFailed
            ? t('The bot could not move.')
            : thinking
              ? t('The bot is thinking…')
              : position.sideToMove === side
                ? t('Your move.')
                : '';
  const last = line.lastMove;

  return (
    <div class="board-page">
      <div class="board-column">
        <Board
          fen={position.fen}
          orientation={side}
          lastMove={last ? [last.from, last.to] : undefined}
          movable={atEnd && status.type === 'ongoing' && position.sideToMove === side && !thinking ? side : undefined}
          dests={position.dests()}
          onMove={move}
        />
      </div>
      <div class="side-panel">
        <div>
          <button type="button" class="link" onClick={() => history.back()}>‹ {t('Back')}</button>
          <div class="panel-header" style={{ marginTop: '0.3rem' }}>
            <h1>{t('Play on')}</h1>
            <label class="toggle">
              {t('Bot strength')}
              <select value={elo} onChange={(e) => updateSettings({ playOutElo: Number(e.currentTarget.value) })}>
                {LEVELS.map((l) => (
                  <option value={l} key={l}>{l}</option>
                ))}
              </select>
            </label>
          </div>
        </div>
        <div class={`feedback ${status.type === 'checkmate' && status.winner === side ? 'good' : status.type === 'checkmate' ? 'bad' : 'info'}`}>
          {thinking && <span class="spinner" style={{ display: 'inline-block', marginRight: 8, verticalAlign: 'middle' }} />}
          {statusLine || '…'}
        </div>
        <MoveList moves={line.moves} index={line.index} onSelect={(i) => setLine(line.go(i))} />
        <div class="button-row wrap" style={{ marginTop: 0 }}>
          <button type="button" disabled={line.moves.length <= startLine.moves.length} onClick={takeBack}>↶ {t('Take back')}</button>
          <button type="button" onClick={() => setLine(startLine)}>{status.type === 'ongoing' ? t('Restart') : t('Try again')}</button>
          <button type="button" onClick={() => openInAnalysis(line.start, line.ucis, line.index, side)}>{t('Open in analysis board')}</button>
          {!playOutRequest.value && <button type="button" onClick={() => navigate('/openings')}>{t('Openings')}</button>}
        </div>
      </div>
    </div>
  );
}
