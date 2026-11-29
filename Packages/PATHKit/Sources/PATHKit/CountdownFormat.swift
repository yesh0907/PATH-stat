import Foundation

/// Compact visual countdowns with explicit units (spoken countdowns are formatted elsewhere).
public enum CountdownFormat {
    /// "Due" at/past zero; "45s" under a minute; otherwise rounded-up minutes as "7m" or
    /// "1h 1m" / "12h 41m". Fractions of a second round down; seconds within a minute round
    /// up so the countdown never makes a train look earlier than it is.
    public static func compact(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "Due" }
        let total = Int(seconds.rounded(.down))
        guard total > 0 else { return "Due" }
        if total >= 60 {
            let minutes = (total + 59) / 60
            if minutes >= 60 {
                return "\(minutes / 60)h \(minutes % 60)m"
            }
            return "\(minutes)m"
        }
        return "\(total)s"
    }
}
