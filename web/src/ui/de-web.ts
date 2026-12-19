// German texts used only by the web app. Shared texts come from the iPhone app's
// App/Resources/de.lproj/Localizable.strings. tests/i18n.test.ts checks that nothing is missing.
export const webStrings: Record<string, string> = {
  // Plurals (the iPhone app uses inflection markup instead)
  '1 game': '1 Partie',
  '%lld games': '%lld Partien',
  '1 new game': '1 neue Partie',
  '%lld new games': '%lld neue Partien',
  '1 analyzed game': '1 analysierte Partie',
  '%lld analyzed games': '%lld analysierte Partien',
  '1 mistake': '1 Fehler',
  '%lld mistakes': '%lld Fehler',
  '1 line': '1 Variante',
  '%lld lines': '%lld Varianten',
  '1 move': '1 Zug',
  '%lld moves': '%lld Züge',
  '1 new move': '1 neuer Zug',
  '%lld new moves': '%lld neue Züge',
  'Added 1 new move.': '1 neuer Zug hinzugefügt.',
  'Added %lld new moves.': '%lld neue Züge hinzugefügt.',
  'You practised 1 line.': 'Du hast 1 Variante geübt.',
  'You practised %lld lines.': 'Du hast %lld Varianten geübt.',
  'Based on your last game.': 'Basierend auf deiner letzten Partie.',
  'Based on your last %lld games.': 'Basierend auf deinen letzten %lld Partien.',
  'In your repertoire for 1 move – then your prepared lines end.': '1 Zug lang in deinem Repertoire – dann enden deine vorbereiteten Varianten.',
  'In your repertoire for %lld moves – then your prepared lines end.': '%lld Züge lang in deinem Repertoire – dann enden deine vorbereiteten Varianten.',

  // Games
  'Enter your chess.com username. Your games are loaded from the public chess.com API and stay in this browser.':
    'Gib deinen chess.com-Benutzernamen ein. Deine Partien werden über die öffentliche chess.com-API geladen und bleiben in diesem Browser.',
  'Delete this game?': 'Diese Partie löschen?',
  'Game not found': 'Partie nicht gefunden',
  Skip: 'Überspringen',
  Copied: 'Kopiert',

  // Openings
  Repertoire: 'Repertoire',
  'Lesson not found': 'Lektion nicht gefunden',
  'Loading…': 'Wird geladen …',
  'Delete %@ and every move after it?': '%@ und alle Züge danach löschen?',
  'Moves your repertoire and practice progress between this browser and the iPhone app: export here, import there (for example via OneDrive or email).':
    'Überträgt dein Repertoire und deinen Übungsfortschritt zwischen diesem Browser und der iPhone-App: hier exportieren, dort importieren (zum Beispiel über OneDrive oder E-Mail).',

  // Settings
  'Stockfish 19 runs in your browser. More depth and time give better evaluations but take longer.':
    'Stockfish 19 läuft in deinem Browser. Mehr Tiefe und Zeit ergeben genauere Bewertungen, dauern aber länger.',
  'Used to import your games and to show results from your side. Review depth 14 takes about a minute per game; more is slower but more precise.':
    'Damit werden deine Partien importiert und Ergebnisse aus deiner Sicht gezeigt. Analysetiefe 14 braucht etwa eine Minute pro Partie; mehr ist langsamer, aber genauer.',
  'Everything stays in this browser: games, reviews and your repertoire. Nothing is uploaded.':
    'Alles bleibt in diesem Browser: Partien, Analysen und dein Repertoire. Nichts wird hochgeladen.',
  'Opening names': 'Eröffnungsnamen',
  'Source code': 'Quellcode',
};
