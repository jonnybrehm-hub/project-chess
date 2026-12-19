// Settings: language, notation, board, engine, chess.com username, about and licences.
import type { ComponentChildren } from 'preact';
import { settings, updateSettings, type Settings } from '../store/settings';
import { Section } from '../ui/components';
import { t } from '../ui/i18n';

const VERSION = '0.3.0';

function Row({ label, children, hint }: { label: string; children: ComponentChildren; hint?: string }) {
  return (
    <div class="row">
      <div class="grow">
        <div>{label}</div>
        {hint && <div class="subtitle">{hint}</div>}
      </div>
      {children}
    </div>
  );
}

function Check({ field }: { field: keyof Settings }) {
  return <input type="checkbox" checked={settings.value[field] as boolean} onChange={(e) => updateSettings({ [field]: e.currentTarget.checked })} />;
}

function NumberSelect({ field, values, suffix = '' }: { field: keyof Settings; values: number[]; suffix?: string }) {
  return (
    <select value={settings.value[field] as number} onChange={(e) => updateSettings({ [field]: Number(e.currentTarget.value) })}>
      {values.map((v) => (
        <option value={v} key={v}>{v}{suffix}</option>
      ))}
    </select>
  );
}

export function SettingsPage() {
  const s = settings.value;
  return (
    <div class="page" style={{ maxWidth: 720 }}>
      <div class="page-header">
        <h1>{t('Settings')}</h1>
      </div>
      <Section title={t('General')}>
        <Row label={t('Language')}>
          <select
            value={s.language}
            onChange={(e) => {
              const language = e.currentTarget.value as Settings['language'];
              updateSettings({ language, notation: language === 'de' ? 'german' : 'english' });
            }}
          >
            <option value="de">Deutsch</option>
            <option value="en">English</option>
          </select>
        </Row>
        <Row label={t('Notation')}>
          <select value={s.notation} onChange={(e) => updateSettings({ notation: e.currentTarget.value as Settings['notation'] })}>
            <option value="german">{t('German (K D T L S)')}</option>
            <option value="english">{t('English (K Q R B N)')}</option>
          </select>
        </Row>
        <Row label={t('Move sounds')}>
          <Check field="soundEnabled" />
        </Row>
      </Section>

      <Section title={t('Board')}>
        <Row label={t('Board colors')}>
          <select value={s.boardColors} onChange={(e) => updateSettings({ boardColors: e.currentTarget.value as Settings['boardColors'] })}>
            <option value="green">{t('Green')}</option>
            <option value="brown">{t('Brown')}</option>
            <option value="blue">{t('Blue')}</option>
          </select>
        </Row>
        <Row label={t('Show coordinates')}>
          <Check field="showCoordinates" />
        </Row>
        <Row label={t('Show best-move arrow')}>
          <Check field="showBestMoveArrow" />
        </Row>
      </Section>

      <Section title={t('Engine')} footer={t('Stockfish 19 runs in your browser. More depth and time give better evaluations but take longer.')}>
        <Row label={t('Search depth')}>
          <NumberSelect field="engineDepth" values={[12, 16, 18, 20, 22, 24, 26, 30]} />
        </Row>
        <Row label={t('Max. time per position')}>
          <NumberSelect field="engineSeconds" values={[3, 5, 10, 20, 30, 60]} suffix=" s" />
        </Row>
        <Row label={t('Lines shown')}>
          <NumberSelect field="engineLines" values={[1, 2, 3, 4, 5]} />
        </Row>
      </Section>

      <Section title={t('Games')} footer={t('Used to import your games and to show results from your side. Review depth 14 takes about a minute per game; more is slower but more precise.')}>
        <Row label={t('chess.com username')}>
          <input class="text-input" style={{ width: 200 }} value={s.chessComUsername} onChange={(e) => updateSettings({ chessComUsername: e.currentTarget.value.trim() })} />
        </Row>
        <Row label={t('Review depth')}>
          <NumberSelect field="reviewDepth" values={[10, 12, 14, 16, 18, 20]} />
        </Row>
        <Row label={t('Analyze new games automatically')}>
          <Check field="autoAnalyze" />
        </Row>
      </Section>

      <Section title={t('About')}>
        <Row label={t('Version')}>
          <span class="muted">{VERSION}</span>
        </Row>
        <p class="small muted" style={{ marginTop: '0.6rem' }}>
          {t('Everything stays in this browser: games, reviews and your repertoire. Nothing is uploaded.')}
        </p>
        <ul class="points small muted">
          <li>Stockfish 19 (GPLv3) via stockfish.js by Nathan Rugg / Chess.com (GPLv3)</li>
          <li>chessground by lichess (GPLv3), chess.js (BSD-2-Clause), Preact (MIT)</li>
          <li>{t('Pieces')}: cburnett, Colin M.L. Burnett (GPLv2+)</li>
          <li>{t('Opening names')}: lichess chess-openings (CC0)</li>
          <li>{t('Move statistics')}: lichess database (CC0)</li>
          <li>FSRS-5 spaced repetition (MIT)</li>
        </ul>
        <p class="small muted">
          Project Chess · GPLv3 ·{' '}
          <a href="https://github.com/jonnybrehm-hub/project-chess" target="_blank" rel="noreferrer">
            {t('Source code')}
          </a>
        </p>
      </Section>
    </div>
  );
}
