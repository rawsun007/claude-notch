import Foundation

/// "Keep ringing until I answer": while a card is blocking Claude on you (a
/// permission to allow, a dangerous command to hold or confirm with Touch ID,
/// a question), replay its alert every few seconds until it is answered.
///
/// One chime is easy to miss when you are at another computer or away from
/// the desk, and the existing re-alert only nudges after three minutes, which
/// is most of the window before the card goes stale. This is for people who
/// would rather be pestered than leave Claude waiting. Off by default: most
/// people find a sound that repeats more annoying than a missed prompt.
///
/// Pure: AppState feeds it the waiting cards and plays whatever it picks.
enum RingUntilAnswered {
    /// What the setting offers, in seconds between rings.
    static let intervals: [TimeInterval] = [3, 5, 10, 20]
    static let defaultInterval: TimeInterval = 5

    /// A card that could be ringing.
    struct Waiting: Equatable {
        let id: UUID
        let receivedAt: Date
        /// Past its decision window: Claude Code has asked in the terminal
        /// instead and an answer here would be discarded, so ringing for it
        /// would only send you to a card that can no longer do anything.
        let expired: Bool
    }

    /// Slack for the timer firing a little early, so a ring due at exactly
    /// one interval is not pushed back a whole extra interval.
    static let tolerance: TimeInterval = 0.5

    /// The card to ring for now, or nil. The oldest live card wins, because
    /// it is the one closest to going stale. A card that arrived less than an
    /// interval ago is left alone: its own first chime has just played.
    static func due(_ waiting: [Waiting], now: Date, lastRing: Date?,
                    interval: TimeInterval) -> Waiting? {
        let gap = interval - tolerance
        if let last = lastRing, now.timeIntervalSince(last) < gap { return nil }
        return waiting
            .filter { !$0.expired && now.timeIntervalSince($0.receivedAt) >= gap }
            .min { $0.receivedAt < $1.receivedAt }
    }

    /// A stored interval, snapped to one the setting offers. A hand-edited or
    /// corrupt state file must not turn this into a sound every 0.1 s.
    static func clamp(_ seconds: TimeInterval?) -> TimeInterval {
        guard let s = seconds, s.isFinite else { return defaultInterval }
        return intervals.min { abs($0 - s) < abs($1 - s) } ?? defaultInterval
    }
}
