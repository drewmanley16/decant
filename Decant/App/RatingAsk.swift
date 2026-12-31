import Foundation

/// When to show Apple's rating pop-up: after the third wine someone saves, and rarely.
enum RatingAsk {
    static let savesKey = "winesSavedCount"
    static let askedKey = "ratingAskedAt"
    static let savesNeeded = 3
    static let gap: TimeInterval = 120 * 86_400

    static func isDue(saves: Int, lastAsked: Double, now: Double) -> Bool {
        saves >= savesNeeded && (lastAsked <= 0 || now - lastAsked >= gap)
    }

    static func countSave(_ store: UserDefaults = .standard) {
        store.set(store.integer(forKey: savesKey) + 1, forKey: savesKey)
    }

    /// True if it's time to ask, and remembers that we did.
    static func take(_ store: UserDefaults = .standard, now: Date = .now) -> Bool {
        let now = now.timeIntervalSince1970
        guard isDue(saves: store.integer(forKey: savesKey), lastAsked: store.double(forKey: askedKey), now: now) else { return false }
        store.set(now, forKey: askedKey)
        return true
    }
}
