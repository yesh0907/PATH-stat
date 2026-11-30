import Foundation

/// Persists favourite destination stations and the last trip in `UserDefaults` as JSON.
///
/// `suiteName` is the hook for sharing with a widget via an App Group; nil uses
/// `UserDefaults.standard`. The defaults object is resolved per access so the store stays a
/// plain `Sendable` value.
public struct TripStore: Sendable {
    public let suiteName: String?

    static let favoriteStationsKey = "PATHStat.favoriteStations"
    static let legacyFavoritesKey = "PATHStat.favorites"
    static let legacyStationPresetsKey = "PATHStat.stationPresets"
    static let lastTripKey = "PATHStat.lastTrip"
    static let lastNearestStationKey = "PATHStat.lastNearestStation"

    /// App Group shared by the app and its widget extension.
    public static let appGroupSuite = "group.com.yesh0907.PATHStat"

    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    /// The App Group store when this process has the App Group entitlement (its container
    /// exists and `UserDefaults(suiteName:)` accepts it), else `UserDefaults.standard`.
    public static var shared: TripStore {
        let hasGroup = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupSuite) != nil
            && UserDefaults(suiteName: appGroupSuite) != nil
        return TripStore(suiteName: hasGroup ? appGroupSuite : nil)
    }

    /// One-time migration from `legacy` (e.g. the pre-App Group standard defaults) and from
    /// legacy route-favourite / station-preset keys.
    ///
    /// - If this store already has `favoriteStationsKey`, does nothing.
    /// - If this store already has legacy keys of its own, migrates them in place.
    /// - Else if `legacy` uses a different suite, copies `legacy.favoriteStations` (migrating
    ///   `legacy`'s legacy keys if needed) and `legacy.lastTrip` (when this store has none).
    /// - Writes `favoriteStations` so later calls are no-ops.
    public func migrateIfNeeded(from legacy: TripStore) {
        guard !hasSavedFavoriteStations else { return }
        if hasLegacyFavorites {
            favoriteStations = migratedLegacyFavorites()
            return
        }
        guard legacy.suiteName != suiteName else { return }
        favoriteStations = legacy.favoriteStations
        if lastTrip == nil, let legacyLast = legacy.lastTrip {
            lastTrip = legacyLast
        }
    }

    /// Migrates legacy route-favourite / station-preset keys in this suite in place when
    /// `favoriteStationsKey` has not been written yet. Safe to call repeatedly.
    public func migrateLegacyInPlaceIfNeeded() {
        guard !hasSavedFavoriteStations, hasLegacyFavorites else { return }
        favoriteStations = migratedLegacyFavorites()
    }

    var hasSavedFavoriteStations: Bool { defaults.object(forKey: Self.favoriteStationsKey) != nil }

    var hasLegacyFavorites: Bool {
        defaults.object(forKey: Self.legacyFavoritesKey) != nil
            || defaults.object(forKey: Self.legacyStationPresetsKey) != nil
    }

    private var defaults: UserDefaults {
        suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    /// Saved destination stations. Falls back to migrating any legacy route favourites /
    /// station presets when present, otherwise `FavoriteStation.defaults` (`Home` = Grove St,
    /// `Work` = 23rd St). An intentionally saved empty list stays empty.
    public var favoriteStations: [FavoriteStation] {
        get {
            if let saved = decode([FavoriteStation].self, Self.favoriteStationsKey) {
                return saved
            }
            if hasLegacyFavorites {
                return migratedLegacyFavorites()
            }
            return FavoriteStation.defaults
        }
        nonmutating set { encode(newValue, Self.favoriteStationsKey) }
    }

    private func migratedLegacyFavorites() -> [FavoriteStation] {
        let trips = decode([Trip].self, Self.legacyFavoritesKey)
        // Before `FavoriteStation`, an absent `stationPresets` key implicitly defaulted to
        // Work (23rd St), while an explicitly saved empty array meant the user removed it.
        let presets: [FavoriteStation.LegacyStationPreset]
        if defaults.object(forKey: Self.legacyStationPresetsKey) != nil {
            presets = decode([FavoriteStation.LegacyStationPreset].self, Self.legacyStationPresetsKey) ?? []
        } else {
            presets = [FavoriteStation.LegacyStationPreset(name: "Work", destination: .twentyThirdStreet)]
        }
        return FavoriteStation.migrate(legacyTrips: trips, legacyPresets: presets)
    }

    public var lastTrip: Trip? {
        get { decode(Trip.self, Self.lastTripKey) }
        nonmutating set {
            if let newValue { encode(newValue, Self.lastTripKey) } else { defaults.removeObject(forKey: Self.lastTripKey) }
        }
    }

    /// The last station a location fix put the rider nearest to. A station code only,
    /// never coordinates, so it is safe to share with the widget.
    public var lastNearestStation: StationCode? {
        get { defaults.string(forKey: Self.lastNearestStationKey).flatMap(StationCode.init(rawValue:)) }
        nonmutating set {
            if let newValue {
                defaults.set(newValue.rawValue, forKey: Self.lastNearestStationKey)
            } else {
                defaults.removeObject(forKey: Self.lastNearestStationKey)
            }
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
