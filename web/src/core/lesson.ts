// Guided opening lessons: one chapter of lessons.pgn each. Port of OpeningLesson.swift.
import { parsePGNTrees, textFor, treeLines, type LocalizedText, type PGNMoveNode, type PGNTree } from './pgn';
import type { Side } from './types';

export interface OpeningLesson {
  id: string;
  side: Side;
  /** Section of the lesson list: "white", "e4", "d4". */
  group: string;
  title: LocalizedText;
  intro: LocalizedText;
  plans: LocalizedText;
  traps: LocalizedText;
  mistakes: LocalizedText;
  tree: PGNTree;
}

export function lessonFromTree(tree: PGNTree): OpeningLesson | null {
  const id = tree.tags.Chapter;
  const side = tree.tags.Side?.toLowerCase();
  if (tree.error || !tree.start.isStandardStart || !id || (side !== 'white' && side !== 'black')) return null;
  const text = (name: string): LocalizedText => {
    const texts: Record<string, string> = {};
    for (const language of ['en', 'de']) {
      const value = tree.tags[name + language.toUpperCase()];
      if (value) texts[language] = value;
    }
    return { texts };
  };
  return {
    id,
    side,
    group: tree.tags.Group ?? side,
    title: text('Title'),
    intro: text('Intro'),
    plans: text('Plans'),
    traps: text('Traps'),
    mistakes: text('Mistakes'),
    tree,
  };
}

export function loadLessons(pgn: string): { lessons: OpeningLesson[]; errors: string[] } {
  const lessons: OpeningLesson[] = [];
  const errors: string[] = [];
  for (const tree of parsePGNTrees(pgn)) {
    const lesson = lessonFromTree(tree);
    if (lesson) lessons.push(lesson);
    else errors.push(`${tree.tags.Chapter ?? '?'}: ${tree.error ?? 'missing tags'}`);
  }
  return { lessons, errors };
}

export const lessonLines = (lesson: OpeningLesson): PGNMoveNode[][] => treeLines(lesson.tree.moves);

/** Points of a list text such as `plans`, split at " | ". */
export function lessonItems(text: LocalizedText, language: string): string[] {
  const value = textFor(text, language);
  if (!value) return [];
  return value
    .split('|')
    .map((s) => s.trim())
    .filter(Boolean);
}
