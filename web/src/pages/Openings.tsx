// Openings overview: setup, practice, lessons, repertoire tools and the backup file.
import { useMemo, useRef, useState } from 'preact/hooks';
import type { Side } from '../core/types';
import {
  bookOf,
  containsLesson,
  exportBackup,
  hasRepertoire,
  importBackup,
  lessonErrors,
  lessons,
  openings,
  openingsLoaded,
  planner,
  useSuggestedRepertoire,
} from '../store/openings';
import { navigate, Section, toast } from '../ui/components';
import { local, plural, t } from '../ui/i18n';
import { ImportRepertoireDialog, lessonGroupTitle, openBuilder, repertoireTitle } from './openingsShared';

export function OpeningsPage() {
  const [importSide, setImportSide] = useState<Side | null>(null);
  const state = openings.value;
  const loaded = openingsLoaded.value;
  const groups = useMemo(() => {
    const result = new Map<string, typeof lessons.value>();
    for (const lesson of lessons.value) result.set(lesson.group, [...(result.get(lesson.group) ?? []), lesson]);
    return [...result.entries()];
  }, [lessons.value]);
  const sides = (['white', 'black'] as Side[]).filter((s) => !bookOf(s).isEmpty);
  const counts = useMemo(() => Object.fromEntries(sides.map((s) => [s, planner(s).counts()])), [state, loaded]);
  const cardCounts = useMemo(() => Object.fromEntries((['white', 'black'] as Side[]).map((s) => [s, bookOf(s).cardPositions().length])), [state]);

  return (
    <div class="page">
      <div class="page-header">
        <h1>{t('Openings')}</h1>
      </div>

      {!hasRepertoire() && (
        <Section title={t('Your repertoire')}>
          <p>
            {t(
              "The suggested repertoire: the London System with White, the Pirc against 1.e4 and the King's Indian against 1.d4 – one setup for each colour, few long lines, typical plans. You can change every move later.",
            )}
          </p>
          <div class="button-row wrap">
            <button type="button" class="primary" disabled={!loaded || lessons.value.length === 0} onClick={useSuggestedRepertoire}>
              ✨ {t('Use the suggested repertoire')}
            </button>
            <button type="button" onClick={() => setImportSide('white')}>{t('Import PGN')}</button>
            <button type="button" onClick={() => openBuilder('white')}>{t('Build my own')}</button>
          </div>
        </Section>
      )}

      {sides.length > 0 && (
        <Section title={t('Practice')} footer={t('Spaced repetition: moves you know come back later, moves you miss come back soon.')}>
          {sides.map((side) => (
            <div class="row clickable" key={side} onClick={() => navigate(`/practice/${side}`)}>
              <span style={{ fontSize: '1.3rem' }}>{side === 'white' ? '⚪' : '⚫'}</span>
              <div class="grow">
                <div class="title">{repertoireTitle(side)}</div>
              </div>
              {counts[side]?.due > 0 && <span class="chip due">{t('%lld due', counts[side].due)}</span>}
              {counts[side]?.new > 0 && <span class="chip new">{t('%lld new', counts[side].new)}</span>}
              <span class="muted">›</span>
            </div>
          ))}
        </Section>
      )}

      {!loaded && <p class="muted">{t('Loading…')}</p>}
      <div class="grid-2">
        {groups.map(([group, list]) => (
          <Section title={lessonGroupTitle(group)} key={group}>
            {list.map((lesson) => (
              <div class="row clickable" key={lesson.id} onClick={() => navigate(`/lesson/${lesson.id}`)}>
                <div class="grow">
                  <div class="title">{local(lesson.title)}</div>
                  <div class="subtitle">{plural(lessonLineCount(lesson.tree.moves), '1 line', '%lld lines')}</div>
                </div>
                {containsLesson(lesson) && <span class="chip ok">{t('In your repertoire')}</span>}
                <span class="muted">›</span>
              </div>
            ))}
          </Section>
        ))}
      </div>

      <Section title={t('Repertoire')} footer={t('Repertoire check compares your chess.com games with your repertoire.')}>
        {(['white', 'black'] as Side[]).map((side) => (
          <div class="row clickable" key={side} onClick={() => openBuilder(side)}>
            <span style={{ fontSize: '1.3rem' }}>🌳</span>
            <div class="grow">
              <div class="title">{repertoireTitle(side)}</div>
              <div class="subtitle">{plural(cardCounts[side], '1 move', '%lld moves')}</div>
            </div>
            <span class="muted">›</span>
          </div>
        ))}
        <div class="row clickable" onClick={() => navigate('/check')}>
          <span style={{ fontSize: '1.3rem' }}>🔎</span>
          <div class="grow">
            <div class="title">{t('Repertoire check')}</div>
          </div>
          <span class="muted">›</span>
        </div>
      </Section>

      <BackupSection />

      {lessonErrors.value.length > 0 && (
        <Section title="Lesson errors">
          {lessonErrors.value.map((e) => (
            <p class="warning small" key={e}>{e}</p>
          ))}
        </Section>
      )}
      {importSide && <ImportRepertoireDialog side={importSide} onClose={() => setImportSide(null)} />}
    </div>
  );
}

function lessonLineCount(nodes: { children: unknown[] }[]): number {
  let count = 0;
  const walk = (list: { children: unknown[] }[]) => {
    for (const node of list) {
      if (node.children.length === 0) count++;
      else walk(node.children as { children: unknown[] }[]);
    }
  };
  walk(nodes);
  return count;
}

function BackupSection() {
  const input = useRef<HTMLInputElement>(null);
  const download = () => {
    const blob = new Blob([exportBackup()], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `project-chess-openings-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };
  const upload = async (file: File | undefined) => {
    if (!file) return;
    if (hasRepertoire() && !confirm(t('Replace your repertoire and practice progress with the file?'))) return;
    const ok = importBackup(await file.text());
    toast(ok ? t('Repertoire and progress imported.') : t('This file is not a Project Chess backup.'));
    if (input.current) input.current.value = '';
  };
  return (
    <Section title={t('Progress file')} footer={t('Moves your repertoire and practice progress between this browser and the iPhone app: export here, import there (for example via OneDrive or email).')}>
      <div class="button-row wrap" style={{ marginTop: 0 }}>
        <button type="button" onClick={download} disabled={!hasRepertoire()}>⬇ {t('Export progress')}</button>
        <button type="button" onClick={() => input.current?.click()}>⬆ {t('Import progress')}</button>
        <input ref={input} type="file" accept=".json,application/json" style={{ display: 'none' }} onChange={(e) => upload(e.currentTarget.files?.[0])} />
      </div>
    </Section>
  );
}
