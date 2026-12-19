// Pieces shared by the opening screens.
import { signal } from '@preact/signals';
import { useState } from 'preact/hooks';
import { lessonItems, type OpeningLesson } from '../core/lesson';
import { Position } from '../core/position';
import type { Side } from '../core/types';
import { importRepertoirePGN } from '../store/openings';
import { Dialog, navigate } from '../ui/components';
import { lang, plural, san, t } from '../ui/i18n';

export const repertoireTitle = (side: Side) => (side === 'white' ? t('White repertoire') : t('Black repertoire'));

export function lessonGroupTitle(group: string): string {
  if (group === 'white') return t('White: London System');
  if (group === 'e4') return t('Black against 1.e4: Pirc Defence');
  if (group === 'd4') return t("Black against 1.d4 and others: King's Indian");
  return group;
}

/** "5. Nf3" or "5… Nf6" for a move played in `position`. */
export function moveLabel(english: string, position: Position): string {
  return `${position.fullmoveNumber}${position.sideToMove === 'white' ? '.' : '…'} ${san(english)}`;
}

/** Numbered text of a line of SAN moves from the start position. */
export function lineText(sans: string[]): string {
  return sans.map((s, i) => (i % 2 === 0 ? `${i / 2 + 1}. ${san(s)}` : san(s))).join(' ');
}

export function LessonIdeas({ lesson }: { lesson: OpeningLesson }) {
  const sections: [string, string[]][] = [
    [t('Plans'), lessonItems(lesson.plans, lang())],
    [t('Traps and tricks'), lessonItems(lesson.traps, lang())],
    [t('Common mistakes'), lessonItems(lesson.mistakes, lang())],
  ];
  return (
    <>
      {sections
        .filter(([, items]) => items.length > 0)
        .map(([title, items]) => (
          <div class="card" key={title}>
            <h3>{title}</h3>
            <ul class="points">
              {items.map((item, i) => (
                <li key={i}>{item}</li>
              ))}
            </ul>
          </div>
        ))}
    </>
  );
}

export function ImportRepertoireDialog({ side: initial, onClose }: { side: Side; onClose: () => void }) {
  const [side, setSide] = useState<Side>(initial);
  const [text, setText] = useState('');
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const run = () => {
    const added = importRepertoirePGN(text, side);
    if (added === null) setMessage({ ok: false, text: t('No readable moves found. Paste PGN that starts from the normal start position.') });
    else setMessage({ ok: true, text: plural(added, 'Added 1 new move.', 'Added %lld new moves.') });
  };
  return (
    <Dialog title={t('Import PGN')} onClose={onClose} wide>
      <div class="button-row" style={{ marginTop: 0, marginBottom: '0.6rem' }}>
        <SidePicker side={side} onChange={setSide} />
      </div>
      <textarea class="text-area" placeholder={t('Paste one or more games in PGN format.')} value={text} onInput={(e) => setText(e.currentTarget.value)} autoFocus />
      <p class="muted small">{t('Lines and variations are added to your repertoire. Moves you already have stay as they are.')}</p>
      {message && <p class={message.ok ? 'good' : 'warning'}>{message.text}</p>}
      <div class="button-row end">
        <button type="button" onClick={onClose}>{message?.ok ? t('Done') : t('Cancel')}</button>
        <button type="button" class="primary" disabled={!text.trim()} onClick={run}>{t('Import')}</button>
      </div>
    </Dialog>
  );
}

export function SidePicker({ side, onChange }: { side: Side; onChange: (side: Side) => void }) {
  return (
    <div class="segmented">
      {(['white', 'black'] as Side[]).map((s) => (
        <button type="button" key={s} class={s === side ? 'selected' : ''} onClick={() => onChange(s)}>
          {s === 'white' ? t('White') : t('Black')}
        </button>
      ))}
    </div>
  );
}

/** Play-out request: the moves to start from and the owner's side. */
export const playOutRequest = signal<{ moves: string[]; side: Side } | null>(null);

export function openPlayOut(moves: string[], side: Side) {
  playOutRequest.value = { moves, side };
  navigate('/playout');
}

/** Builder request: open the builder for `side` at the position after `moves`. */
export const builderRequest = signal<{ side: Side; moves: string[] } | null>(null);

export function openBuilder(side: Side, moves: string[] = []) {
  builderRequest.value = { side, moves };
  navigate(`/builder/${side}`);
}
