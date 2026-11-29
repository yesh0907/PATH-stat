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

    public var id: String { station.rawValue }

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

    /// Converts legacy route favourites (`[Trip]`) and legacy station presets into a single
    /// deduplicated list of station favourites. Preserves every nickname (explicit station presets
    /// take precedence when both name the same station; later entries fill in a missing nickname).
    static func migrate(legacyTrips: [Trip]?, legacyPresets: [LegacyStationPreset]?) -> [FavoriteStation] {
        var result: [FavoriteStation] = []
        var indexByStation: [StationCode: Int] = [:]

        func merge(station: StationCode, rawNickname: String?) {
            let clean = rawNickname.flatMap(Self.sanitized)
            if let existingIndex = indexByStation[station] {
                if result[existingIndex].nickname == nil, let clean {
                    result[existingIndex].nickname = clean
                }
            } else {
                indexByStation[station] = result.count
                result.append(FavoriteStation(station: station, nickname: clean))
            }
        }

        if let legacyPresets {
            for preset in legacyPresets {
                merge(station: preset.destination, rawNickname: preset.name)
            }
        }
        if let legacyTrips {
            for trip in legacyTrips {
                merge(station: trip.destination, rawNickname: trip.name)
            }
        }
        return result
    }
}
