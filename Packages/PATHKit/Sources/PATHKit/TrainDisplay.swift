import Foundation

/// Display strings for dense train cards.
public extension TrainArrival {
    /// The terminal station when the feed identifies one; otherwise the headsign without a
    /// routing qualifier such as "via Hoboken". Keeps long service-pattern headsigns glanceable.
    var displayHeadsign: String {
        if let target {
            return StationCatalog.station(target).name
        }
        let fallback = headsign.isEmpty ? "PATH train" : headsign
        guard let via = fallback.range(of: " via ", options: .caseInsensitive) else { return fallback }
        return String(fallback[..<via.lowerBound])
    }

    /// The route detail split so a service qualifier can sit on its own line in dense cards.
    var lineDetail: (primary: String, secondary: String?) {
        guard let line else { return ("PATH", nil) }
        if line == .journalSquare33rdViaHoboken {
            return ("Journal Square–33rd St", "via Hoboken")
        }
        return (line.displayName, nil)
    }
}
