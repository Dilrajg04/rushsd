import Foundation

public enum RushFormat {
    public static let timeZone = TimeZone(identifier: "America/Los_Angeles")!

    /// Whole minutes until `date`, rounded down so riders never think they have more time.
    public static func minutesUntil(_ date: Date, from now: Date) -> Int {
        max(0, Int((date.timeIntervalSince(now) / 60).rounded(.down)))
    }

    /// "Now" under a minute, otherwise "4 min". Widgets prefer `Text(date, style: .timer)`;
    /// this is for places that can't tick (accessibility labels, notifications).
    public static func countdownText(_ date: Date, from now: Date) -> String {
        let m = minutesUntil(date, from: now)
        return m == 0 ? "Now" : "\(m) min"
    }

    /// Arrival clock time in San Diego time, in the user's 12/24-hour style ("7:54 AM", "07:54").
    public static func clockText(_ date: Date, locale: Locale = .current) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate("jmm")
        return f.string(from: date)
    }

    public static func text(_ date: Date, mode: DisplayMode, now: Date, locale: Locale = .current) -> String {
        mode == .countdown ? countdownText(date, from: now) : clockText(date, locale: locale)
    }
}
