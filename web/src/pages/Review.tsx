// Game review: evaluation graph, classified moves with plain-language explanations, accuracy.
import { useMemo, useState } from 'preact/hooks';
import { displayScore, expectedScore } from '../core/engineScore';
import { recordStart, type Opening, type Termination } from '../core/games';
import { GameLine } from '../core/gameLine';
import { numberedLine } from '../core/notation';
import { isNotableClass, reportCount, reportOrder, type GameReport, type MoveReview } from '../core/review';
import { opposite, type PieceKind } from '../core/types';
import { analyzer } from '../engine/analyzer';
import { gamePuzzles, gameReport, games, userSide } from '../store/games';
import { settings } from '../store/settings';
import { Board, type DrawShape } from '../ui/Board';
import { ClassBadge, classColor, classSymbol, classTitle, copyText, Empty, EvalBar, formatDate, MoveList, navigate, NavButtons, useKeys } from '../ui/components';
import { san, t } from '../ui/i18n';
import { linePGN, openInAnalysis } from './Analysis';
import { timeClassTitle } from './Games';

const terminationTitle: Record<Termination, string> = { // i18n
  checkmate: 'Checkmate',
  resignation: 'Resignation',
  timeout: 'Time',
  abandoned: 'Abandoned',
  agreement: 'Agreement',
  repetition: 'Repetition',
  stalemate: 'Stalemate',
  insufficientMaterial: 'Insufficient material',
  fiftyMoves: 'Fifty-move rule',
  timeoutVsInsufficient: 'Time vs. insufficient material',
};

const pieceWins: Record<string, [string, string]> = { // i18n
  knight: ['This allows %@, winning a knight.', '%@ would have won a knight.'],
  bishop: ['This allows %@, winning a bishop.', '%@ would have won a bishop.'],
  rook: ['This allows %@, winning a rook.', '%@ would have won a rook.'],
  queen: ['This allows %@, winning the queen.', '%@ would have won the queen.'],
};

/** Plain-language explanation of a classification (same texts as the iPhone app). */
export function reviewLines(review: MoveReview, opening?: Opening): string[] {
  const best = review.bestLine[0] ? san(review.bestLine[0]) : '';
  const reply = review.replyLine[0] ? san(review.replyLine[0]) : '';
  const lines: string[] = [];
  switch (review.classification) {
    case 'brilliant':
      lines.push(t('A brilliant sacrifice: giving up material here is the strongest move.'));
      break;
    case 'great':
      lines.push(t('The only good move in this position – well found!'));
      break;
    case 'best':
      lines.push(t("The engine's top choice."));
      break;
    case 'excellent':
      lines.push(best ? t('Almost as strong as the best move, %@.', best) : t('Almost as strong as the best move.'));
      break;
    case 'good':
      lines.push(best ? t('A solid move, but %@ was stronger.', best) : t('A solid move.'));
      break;
    case 'book':
      lines.push(opening ? t('Opening theory: %@', opening.name) : t('A well-known opening move.'));
      break;
    case 'forced':
      lines.push(t('The only legal move.'));
      break;
    default: {
      if (review.classification === 'miss') lines.push(t('The previous move was a mistake, but this one lets the chance slip.'));
      const insight = review.insight;
      if (insight.type === 'allowsMate') {
        lines.push(insight.moves === 1 ? t('This allows mate in one: %@.', reply) : t('This allows a forced mate in %lld moves, starting with %@.', insight.moves, reply));
      } else if (insight.type === 'missedMate') {
        lines.push(insight.moves === 1 ? t('Mate in one was possible with %@.', best) : t('A forced mate in %lld moves was possible, starting with %@.', insight.moves, best));
      } else if (insight.type === 'losesPiece' && pieceWins[insight.kind]) {
        lines.push(t(pieceWins[insight.kind][0], reply));
      } else if (insight.type === 'missedCapture' && pieceWins[insight.kind as PieceKind]) {
        lines.push(t(pieceWins[insight.kind][1], best));
      }
      if (best) lines.push(t('Better was %@.', best));
    }
  }
  return lines;
}

export function ReviewPage({ id }: { id: string }) {
  const game = games.value.find((g) => g.id === id);
  const [index, setIndex] = useState(0);
  const [flipped, setFlipped] = useState(false);
  const line = useMemo(() => (game ? GameLine.fromMoves(recordStart(game), game.moves) : new GameLine()), [game?.id]);
  const count = line.moves.length;
  const go = (i: number) => setIndex(Math.max(0, Math.min(count, i)));
  useKeys({
    ArrowLeft: () => go(index - 1),
    ArrowRight: () => go(index + 1),
    ArrowUp: () => go(0),
    ArrowDown: () => go(count),
    f: () => setFlipped(!flipped),
  });
  if (!game) return <Empty title={t('Game not found')} />;

  const report = gameReport(game);
  const side = userSide(game);
  const orientation = flipped ? opposite(side ?? 'white') : side ?? 'white';
  const shown = line.go(index);
  const last = shown.lastMove;
  const review = report && index > 0 ? report.moves[index - 1] : undefined;
  const firstPly = (line.start.fullmoveNumber - 1) * 2 + (line.start.sideToMove === 'black' ? 1 : 0);
  const queuePosition = analyzer.queue.value.indexOf(game.id);
  const puzzles = report ? gamePuzzles(game) : [];

  const shapes: DrawShape[] = [];
  if (review && review.bestMove && !['best', 'book', 'forced', 'brilliant', 'great'].includes(review.classification)) {
    shapes.push({ orig: review.bestMove.slice(0, 2) as never, dest: review.bestMove.slice(2, 4) as never, brush: 'green' });
  }
  const marks = review ? [{ square: review.played.to, color: classColor[review.classification], label: classSymbol[review.classification] }] : [];

  const pgn = () => {
    const tags = [`[White "${game.white}"]`, `[Black "${game.black}"]`, `[Result "${game.result}"]`].join('\n');
    return `${tags}\n${linePGN(line).replace(/\*$/, game.result)}`;
  };

  return (
    <div class="board-page">
      <div class="board-column">
        <div class="board-with-bar">
          <EvalBar score={report?.whiteScores[index]} orientation={orientation} />
          <Board fen={shown.current.fen} orientation={orientation} lastMove={last ? [last.from, last.to] : undefined} shapes={shapes} marks={marks} />
        </div>
        <NavButtons index={index} count={count} onGo={go}>
          <button type="button" title={t('Flip board')} onClick={() => setFlipped(!flipped)}>⇅</button>
        </NavButtons>
      </div>
      <div class="side-panel">
        <div>
          <button type="button" class="link" onClick={() => navigate('/games')}>‹ {t('Games')}</button>
          <h1 style={{ marginTop: '0.3rem' }}>
            {game.white}
            {game.whiteElo ? <span class="muted"> ({game.whiteElo})</span> : null} – {game.black}
            {game.blackElo ? <span class="muted"> ({game.blackElo})</span> : null}
          </h1>
          <p class="muted small">
            {game.result} · {timeClassTitle(game.timeClass)} · {formatDate(game.date)}
            {game.termination ? ` · ${t(terminationTitle[game.termination])}` : ''}
            {game.opening ? ` · ${game.opening.eco} ${game.opening.name}` : ''}
          </p>
        </div>

        {report ? (
          <>
            <EvalGraph report={report} index={index} onSelect={go} />
            {review ? <ExplanationCard review={review} opening={game.opening} firstPly={firstPly} /> : <SummaryCard report={report} side={side} />}
            <div class="button-row wrap" style={{ marginTop: 0 }}>
              {puzzles.length > 0 && (
                <button type="button" class="primary" onClick={() => navigate(`/retry/${encodeURIComponent(game.id)}`)}>
                  🎯 {t('Retry mistakes (%lld)', puzzles.length)}
                </button>
              )}
              {review && <button type="button" onClick={() => go(0)}>{t('Full report')}</button>}
            </div>
          </>
        ) : (
          <div class="card">
            {queuePosition === 0 ? (
              <>
                <p>{t('Stockfish is analyzing the game…')}</p>
                <div class="progress"><div style={{ width: `${analyzer.progress.value * 100}%` }} /></div>
              </>
            ) : queuePosition > 0 ? (
              <p class="muted">{t('Waiting for analysis')}</p>
            ) : (
              <button type="button" class="primary" onClick={() => analyzer.enqueue([game.id], true)}>{t('Analyze game')}</button>
            )}
          </div>
        )}

        <MoveList moves={line.moves} firstPly={firstPly} index={index} onSelect={go} badge={(i) => report?.moves[i]?.classification} />
        <div class="button-row wrap" style={{ marginTop: 0 }}>
          <button type="button" onClick={() => openInAnalysis(line.start, game.moves, index, orientation)}>{t('Open in analysis board')}</button>
          {report && (
            <button type="button" onClick={() => analyzer.enqueue([game.id], true)} disabled={queuePosition >= 0}>
              {t('Analyze again')}
            </button>
          )}
          <button type="button" onClick={() => copyText(pgn())}>{t('Copy PGN')}</button>
          {game.url && (
            <a class="button" href={game.url} target="_blank" rel="noreferrer">{t('Open on chess.com')}</a>
          )}
        </div>
        {report && game.review && <p class="muted small">{t('Analysis depth')}: {game.review.depth}</p>}
      </div>
    </div>
  );
}

function ExplanationCard({ review, opening, firstPly }: { review: MoveReview; opening?: Opening; firstPly: number }) {
  const ply = firstPly + review.ply;
  const number = `${Math.floor(ply / 2) + 1}${ply % 2 === 0 ? '.' : '…'}`;
  const showBest = ['good', 'excellent', 'inaccuracy', 'mistake', 'miss', 'blunder'].includes(review.classification);
  return (
    <div class="card" style={{ borderLeft: `4px solid ${classColor[review.classification]}` }}>
      <div class="panel-header">
        <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
          <ClassBadge c={review.classification} size={22} />
          <strong>
            {number} {san(review.played.san)}
          </strong>
          <strong style={{ color: classColor[review.classification] }}>{classTitle(review.classification)}</strong>
        </div>
        <span class="muted small">
          {displayScore(review.scoreBefore)} → {displayScore(review.scoreAfter)}
        </span>
      </div>
      {reviewLines(review, opening).map((text, i) => (
        <p key={i}>{text}</p>
      ))}
      {showBest && review.bestLine.length > 0 && (
        <p class="muted small">{t('Best line: %@', numberedLine(review.bestLine, ply, settings.value.notation))}</p>
      )}
    </div>
  );
}

function SummaryCard({ report, side }: { report: GameReport; side: 'white' | 'black' | null }) {
  const rows = reportOrder.filter((c) => reportCount(report, c, 'white') + reportCount(report, c, 'black') > 0 || isNotableClass(c));
  const accuracy = (value?: number) => (value === undefined ? '–' : value.toFixed(1));
  return (
    <div class="card">
      <h3>{t('Report')}</h3>
      <table class="summary-table">
        <thead>
          <tr>
            <th />
            <th>{t('White')}{side === 'white' ? ' ★' : ''}</th>
            <th>{t('Black')}{side === 'black' ? ' ★' : ''}</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td><strong>{t('Accuracy')}</strong></td>
            <td><strong>{accuracy(report.accuracyWhite)}</strong></td>
            <td><strong>{accuracy(report.accuracyBlack)}</strong></td>
          </tr>
          <tr>
            <td>{t('Performance')}</td>
            <td>{report.ratingWhite ?? '–'}</td>
            <td>{report.ratingBlack ?? '–'}</td>
          </tr>
          {rows.map((c) => (
            <tr key={c}>
              <td>
                <span class="label-cell"><ClassBadge c={c} size={16} /> {classTitle(c)}</span>
              </td>
              <td style={{ color: classColor[c] }}>{reportCount(report, c, 'white')}</td>
              <td style={{ color: classColor[c] }}>{reportCount(report, c, 'black')}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <p class="footer">{t('Performance is a rough estimate from the average centipawn loss of this one game.')}</p>
    </div>
  );
}

function EvalGraph({ report, index, onSelect }: { report: GameReport; index: number; onSelect: (i: number) => void }) {
  const values = report.whiteScores.map(expectedScore);
  const width = 400;
  const height = 90;
  const n = Math.max(1, values.length - 1);
  const x = (i: number) => (i / n) * width;
  const y = (v: number) => height - v * height;
  const area = `M0,${height} ` + values.map((v, i) => `L${x(i).toFixed(1)},${y(v).toFixed(1)}`).join(' ') + ` L${width},${height} Z`;
  const click = (event: MouseEvent) => {
    const rect = (event.currentTarget as SVGElement).getBoundingClientRect();
    onSelect(Math.round(((event.clientX - rect.left) / rect.width) * n));
  };
  return (
    <svg class="graph" viewBox={`0 0 ${width} ${height}`} preserveAspectRatio="none" onClick={click} aria-label={t('Evaluation graph')}>
      <path d={area} fill="#f4f4f4" />
      <line x1="0" x2={width} y1={height / 2} y2={height / 2} stroke="#888" stroke-width="0.5" />
      <line x1={x(index)} x2={x(index)} y1="0" y2={height} stroke="#5c8bb0" stroke-width="1.5" />
      {report.moves.map((m) =>
        m.classification === 'mistake' || m.classification === 'blunder' || m.classification === 'miss' || m.classification === 'brilliant' || m.classification === 'great' ? (
          <circle key={m.ply} cx={x(m.ply + 1)} cy={y(values[m.ply + 1])} r="3.2" fill={classColor[m.classification]} stroke="#222" stroke-width="0.6" />
        ) : null,
      )}
    </svg>
  );
}
