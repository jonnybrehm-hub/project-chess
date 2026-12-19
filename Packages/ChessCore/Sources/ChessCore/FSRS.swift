import Foundation

/// How well a move was remembered.
public enum Rating: Int, Codable, Sendable, CaseIterable {
  case again = 1, hard, good, easy
}

/// Memory state of one practice card (a position where the owner has to find the move).
public struct CardState: Codable, Hashable, Sendable {
  /// Days until recall probability falls to 90 %.
  public var stability: Double
  /// 1 (easy) … 10 (hard).
  public var difficulty: Double
  public var due: Date
  public var lastReview: Date
  public var reps: Int
  public var lapses: Int

  public init(stability: Double, difficulty: Double, due: Date, lastReview: Date, reps: Int, lapses: Int) {
    self.stability = stability
    self.difficulty = difficulty
    self.due = due
    self.lastReview = lastReview
    self.reps = reps
    self.lapses = lapses
  }

  public func isDue(at date: Date) -> Bool { due <= date }
}

/// The FSRS-5 spaced repetition scheduler (open-spaced-repetition, MIT) with its default weights.
public struct FSRS: Sendable {
  public static let defaultWeights: [Double] = [
    0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046, 1.54575, 0.1192,
    1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315, 2.9898, 0.51655, 0.6621,
  ]
  private static let decay = -0.5
  private static let factor = 19.0 / 81.0
  /// A forgotten move comes back this soon, in the same session or day.
  public static let relearnDelay: TimeInterval = 10 * 60

  public var weights: [Double]
  public var desiredRetention: Double
  public var maximumInterval: Double

  public init(weights: [Double] = FSRS.defaultWeights, desiredRetention: Double = 0.9, maximumInterval: Double = 365) {
    self.weights = weights
    self.desiredRetention = desiredRetention
    self.maximumInterval = maximumInterval
  }

  /// Probability of recalling the card after `days` (0…1).
  public func retrievability(stability: Double, days: Double) -> Double {
    pow(1 + Self.factor * max(0, days) / stability, Self.decay)
  }

  public func retrievability(of card: CardState, at date: Date) -> Double {
    retrievability(stability: card.stability, days: date.timeIntervalSince(card.lastReview) / 86_400)
  }

  /// Days until recall probability falls to the desired retention.
  public func interval(stability: Double) -> Double {
    let days = stability / Self.factor * (pow(desiredRetention, 1 / Self.decay) - 1)
    return min(maximumInterval, max(1, days.rounded()))
  }

  /// The card after a review with `rating`. `card` is nil for a new card.
  public func review(_ card: CardState?, rating: Rating, at date: Date) -> CardState {
    let w = weights
    let grade = Double(rating.rawValue)
    var stability: Double
    var difficulty: Double
    var reps = 1
    var lapses = 0

    if let card {
      reps = card.reps + 1
      lapses = card.lapses
      let days = date.timeIntervalSince(card.lastReview) / 86_400
      difficulty = nextDifficulty(card.difficulty, grade: grade)
      if days < 1 {
        // Reviewed again on the same day.
        stability = card.stability * exp(w[17] * (grade - 3 + w[18]))
      } else {
        let r = retrievability(stability: card.stability, days: days)
        if rating == .again {
          lapses += 1
          let forgotten =
            w[11] * pow(card.difficulty, -w[12]) * (pow(card.stability + 1, w[13]) - 1) * exp(w[14] * (1 - r))
          stability = min(forgotten, card.stability)
        } else {
          let hardPenalty = rating == .hard ? w[15] : 1
          let easyBonus = rating == .easy ? w[16] : 1
          stability =
            card.stability
            * (1 + exp(w[8]) * (11 - card.difficulty) * pow(card.stability, -w[9]) * (exp(w[10] * (1 - r)) - 1)
              * hardPenalty * easyBonus)
        }
      }
    } else {
      stability = w[rating.rawValue - 1]
      difficulty = initialDifficulty(grade: grade)
    }

    stability = max(0.01, stability)
    let due =
      rating == .again
      ? date.addingTimeInterval(Self.relearnDelay)
      : date.addingTimeInterval(interval(stability: stability) * 86_400)
    return CardState(
      stability: stability, difficulty: difficulty, due: due, lastReview: date, reps: reps, lapses: lapses)
  }

  private func initialDifficulty(grade: Double) -> Double {
    clampDifficulty(weights[4] - exp(weights[5] * (grade - 1)) + 1)
  }

  private func nextDifficulty(_ difficulty: Double, grade: Double) -> Double {
    let delta = -weights[6] * (grade - 3)
    let damped = difficulty + delta * (10 - difficulty) / 9
    let easyStart = weights[4] - exp(weights[5] * 3) + 1
    return clampDifficulty(weights[7] * easyStart + (1 - weights[7]) * damped)
  }

  private func clampDifficulty(_ value: Double) -> Double { min(10, max(1, value)) }
}
