import Foundation

/// Whether a saved favourite destination can be reached directly from the currently viewed station.
public enum FavoriteReachability: Equatable, Sendable {
    /// At least one PATH line serves `origin` → `station` directly.
    case reachable
    /// The rider is already viewing `station`.
    case currentStation
    /// No single PATH line serves `origin` → `station` directly (requires a transfer).
    case noDirectTrain
}

/// A saved destination station with an optional nickname, e.g. `Home` (Grove St) or `Work` (23rd St).
/// Reachable favourites become quick-pick segments in the direction control; unreachable ones
/// appear disabled in the More menu with a short reason.
public struct FavoriteStation: Codable, Hashable, Sendable, Identifiable {
    public static let maxNicknameLength = 20

    public let station: StationCode
    public var nickname: String?

    public init(station: StationCode, nickname: String? = nil) {
        self.station = station
        self.nickname = nickname.flatMap(Self.sanitized)
    }

    /// Unique identifier for a favourite entry. Distinct nicknames for the same station (for
    /// example, migrated legacy presets) keep distinct IDs so none are collapsed or lost.
    public var id: String {
        if let nickname {
            return "\(station.rawValue):\(nickname.lowercased())"
        }
        return station.rawValue
    }

    /// The nickname when set, otherwise the station's short name ("Grove St", "23rd St").
    public var displayName: String {
        nickname ?? StationCatalog.station(station).shortName
    }

    /// Seeded defaults for a fresh install: Grove St "Home" and 23rd St "Work".
    public static let home = FavoriteStation(station: .groveStreet, nickname: "Home")
    public static let work = FavoriteStation(station: .twentyThirdStreet, nickname: "Work")
    public static let defaults: [FavoriteStation] = [.home, .work]

    /// `name` trimmed and cut to `maxNicknameLength`; nil when nothing is left.
    public static func sanitized(_ name: String) -> String? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNicknameLength))
            .trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Reachability of `station` from `origin` on a single PATH line ("toward X" semantics).
    public func reachability(from origin: StationCode) -> FavoriteReachability {
        if station == origin { return .currentStation }
        return StationCatalog.lines(serving: origin, to: station).isEmpty ? .noDirectTrain : .reachable
    }

    /// Whether one line serves `origin` → `station` directly.
    public func isReachable(from origin: StationCode) -> Bool {
        reachability(from: origin) == .reachable
    }

    /// Legacy station-preset wire format from PR #26, kept only for one-time migration.
    struct LegacyStationPreset: Codable, Sendable {
        let name: String
        let destination: StationCode
    }

    /// Converts legacy route favourites (`[Trip]`) and legacy station presets into station
    /// favourites without dropping any distinct saved nickname.
    ///
    /// - Explicit `legacyPresets` keep their order and every distinct saved name (two presets for
    ///   the same station with different names both survive).
    /// - `legacyTrips` merge in by destination: the built-in `Trip.goingHome` route maps to the
    ///   seeded `Home` (Grove St) favourite rather than inheriting the route title "Going home",
    ///   while custom named routes keep their nicknames (adding a distinct entry if the station
    ///   already has a different nickname, or naming an unnamed entry).
    /// - When `seedHomeIfMissing` is true and non-empty legacy data contains no Grove St
    ///   favourite (e.g., custom legacy routes omitting Grove St), `FavoriteStation.home` is
    ///   seeded at the front.
    static func migrate(
        legacyTrips: [Trip]?,
        legacyPresets: [LegacyStationPreset]?,
        seedHomeIfMissing: Bool = true
    ) -> [FavoriteStation] {
        var result: [FavoriteStation] = []

        func merge(station: StationCode, rawNickname: String?) {
            let clean = rawNickname.flatMap(Self.sanitized)
            if let clean {
                if result.contains(where: {
                    $0.station == station
                        && $0.nickname?.caseInsensitiveCompare(clean) == .orderedSame
                }) {
                    return
                }
                if let unnamedIndex = result.firstIndex(where: { $0.station == station && $0.nickname == nil }) {
                    result[unnamedIndex].nickname = clean
                    return
                }
                result.append(FavoriteStation(station: station, nickname: clean))
            } else {
                if !result.contains(where: { $0.station == station }) {
                    result.append(FavoriteStation(station: station, nickname: nil))
                }
            }
        }

        if let legacyPresets {
            for preset in legacyPresets {
                merge(station: preset.destination, rawNickname: preset.name)
            }
        }

        var sawBuiltInGoingHome = false
        if let legacyTrips {
            for trip in legacyTrips {
                if trip == .goingHome {
                    sawBuiltInGoingHome = true
                    continue
                }
                merge(station: trip.destination, rawNickname: trip.name)
            }
        }

        // An unnamed favourite for a seeded station (e.g. an unnamed legacy Newport → Grove St
        // or Grove St → 23rd St route) gets the seed nickname instead of suppressing the seed.
        for seed in Self.defaults {
            if let unnamedIndex = result.firstIndex(where: { $0.station == seed.station && $0.nickname == nil }) {
                result[unnamedIndex].nickname = seed.nickname
                if seed.station == .groveStreet && (sawBuiltInGoingHome || seedHomeIfMissing) {
                    let home = result.remove(at: unnamedIndex)
                    result.insert(home, at: 0)
                }
            }
        }

        let hasGrove = result.contains { $0.station == .groveStreet }
        if !hasGrove && (sawBuiltInGoingHome || (seedHomeIfMissing && !result.isEmpty)) {
            result.insert(.home, at: 0)
        }
        return result
    }
}
