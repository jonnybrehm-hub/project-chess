// FSRS-5 spaced repetition (open-spaced-repetition, MIT) with default weights. Port of FSRS.swift.

export type Rating = 1 | 2 | 3 | 4;
export const Rating = { again: 1, hard: 2, good: 3, easy: 4 } as const;

/** Memory state of one practice card. Dates are milliseconds since 1970. */
export interface CardState {
  /** Days until recall probability falls to 90 %. */
  stability: number;
  /** 1 (easy) … 10 (hard). */
  difficulty: number;
  due: number;
  lastReview: number;
  reps: number;
  lapses: number;
}

export const isDue = (card: CardState, now: number) => card.due <= now;

export const defaultWeights = [
  0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046, 1.54575, 0.1192, 1.01925, 1.9395, 0.11, 0.29605,
  2.2698, 0.2315, 2.9898, 0.51655, 0.6621,
];

const DECAY = -0.5;
const FACTOR = 19 / 81;
const DAY = 86_400_000;
/** A forgotten move comes back this soon. */
export const RELEARN_DELAY = 10 * 60 * 1000;

export class FSRS {
  constructor(
    readonly weights = defaultWeights,
    readonly desiredRetention = 0.9,
    readonly maximumInterval = 365,
  ) {}

  retrievability(stability: number, days: number): number {
    return Math.pow(1 + (FACTOR * Math.max(0, days)) / stability, DECAY);
  }

  /** Days until recall probability falls to the desired retention. */
  interval(stability: number): number {
    const days = (stability / FACTOR) * (Math.pow(this.desiredRetention, 1 / DECAY) - 1);
    return Math.min(this.maximumInterval, Math.max(1, Math.round(days)));
  }

  /** The card after a review; `card` is undefined for a new card. */
  review(card: CardState | undefined, rating: Rating, now: number): CardState {
    const w = this.weights;
    let stability: number;
    let difficulty: number;
    let reps = 1;
    let lapses = 0;
    if (card) {
      reps = card.reps + 1;
      lapses = card.lapses;
      const days = (now - card.lastReview) / DAY;
      difficulty = this.nextDifficulty(card.difficulty, rating);
      if (days < 1) {
        stability = card.stability * Math.exp(w[17] * (rating - 3 + w[18]));
      } else {
        const r = this.retrievability(card.stability, days);
        if (rating === Rating.again) {
          lapses++;
          const forgotten =
            w[11] *
            Math.pow(card.difficulty, -w[12]) *
            (Math.pow(card.stability + 1, w[13]) - 1) *
            Math.exp(w[14] * (1 - r));
          stability = Math.min(forgotten, card.stability);
        } else {
          const hardPenalty = rating === Rating.hard ? w[15] : 1;
          const easyBonus = rating === Rating.easy ? w[16] : 1;
          stability =
            card.stability *
            (1 +
              Math.exp(w[8]) *
                (11 - card.difficulty) *
                Math.pow(card.stability, -w[9]) *
                (Math.exp(w[10] * (1 - r)) - 1) *
                hardPenalty *
                easyBonus);
        }
      }
    } else {
      stability = w[rating - 1];
      difficulty = this.clamp(w[4] - Math.exp(w[5] * (rating - 1)) + 1);
    }
    stability = Math.max(0.01, stability);
    const due = rating === Rating.again ? now + RELEARN_DELAY : now + this.interval(stability) * DAY;
    return { stability, difficulty, due, lastReview: now, reps, lapses };
  }

  private nextDifficulty(difficulty: number, rating: number): number {
    const w = this.weights;
    const delta = -w[6] * (rating - 3);
    const damped = difficulty + (delta * (10 - difficulty)) / 9;
    const easyStart = w[4] - Math.exp(w[5] * 3) + 1;
    return this.clamp(w[7] * easyStart + (1 - w[7]) * damped);
  }

  private clamp(value: number) {
    return Math.min(10, Math.max(1, value));
  }
}
