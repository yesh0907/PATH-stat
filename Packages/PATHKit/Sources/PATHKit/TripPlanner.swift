import CoreLocation
import Foundation

/// Direction of a fixed-station widget relative to Grove St.
public enum WidgetStationDirection: Sendable, Hashable {
    case to, from
}

/// Picks which trip to show when the app opens and which destinations appear in quick picks.
public enum TripPlanner {
    public static let homeStation: StationCode = .groveStreet
    public static let workStation: StationCode = .twentyThirdStreet

    /// The smart trip for a rider whose nearest station is `nearest`: at (or without) Grove St
    /// the commute preset Grove St → 33rd St; everywhere else the way home — every station
    /// reaches Grove St on one line. 23rd St → Grove St keeps the "Going home" preset name.
    public static func smartTrip(nearest: StationCode?) -> Trip {
        smartTrip(nearest: nearest, favorites: [])
    }

    /// Favorites-aware smart trip. At (or without) Grove St it goes to the first quick-pick
    /// destination (`quickDestinations`), so the initial selection matches the first tab: the
    /// first directly reachable favorite in favorite order, else 33rd St. Elsewhere it is
    /// unchanged: the way home.
    public static func smartTrip(nearest: StationCode?, favorites: [FavoriteStation]) -> Trip {
        guard let nearest, nearest != homeStation else {
            let first = quickDestinations(from: homeStation, favorites: favorites).first ?? .thirtyThirdStreet
            return Trip.route(from: homeStation, to: first)
        }
        return Trip.route(from: nearest, to: homeStation)
    }

    /// The widget's smart trip. At (or without) Grove St: Grove St to the first reachable
    /// non-home favorite in favorite order, named for it ("Grove St → Work"), else
    /// Grove St → 33rd St. Elsewhere: the way home, named for the Home favorite's nickname.
    public static func widgetSmartTrip(nearest: StationCode?, favorites: [FavoriteStation]) -> Trip {
        guard let nearest, nearest != homeStation else {
            let homeShort = StationCatalog.station(homeStation).shortName
            if let favorite = favorites.first(where: { $0.station != homeStation && $0.isReachable(from: homeStation) }) {
                return Trip(origin: homeStation, destination: favorite.station, name: "\(homeShort) → \(favorite.displayName)")
            }
            return .groveTo33rd
        }
        guard let home = favorites.first(where: { $0.station == homeStation }) else {
            return Trip.route(from: nearest, to: homeStation)
        }
        return homeTrip(from: nearest, favorite: home)
    }

    /// Grove St → `station`, named for its favorite nickname; nil when `station` is Grove St
    /// or no line serves the pair.
    public static func widgetToStationTrip(_ station: StationCode, favorites: [FavoriteStation]) -> Trip? {
        guard station != homeStation, !StationCatalog.lines(serving: homeStation, to: station).isEmpty else { return nil }
        let homeShort = StationCatalog.station(homeStation).shortName
        let name = favorites.first { $0.station == station }?.nickname.map { "\(homeShort) → \($0)" }
        return Trip(origin: homeStation, destination: station, name: name)
    }

    /// `station` → Grove St, named for the Home favorite; nil when `station` is Grove St
    /// or no line serves the pair.
    public static func widgetFromStationTrip(_ station: StationCode, favorites: [FavoriteStation]) -> Trip? {
        guard station != homeStation, !StationCatalog.lines(serving: station, to: homeStation).isEmpty else { return nil }
        guard let home = favorites.first(where: { $0.station == homeStation }) else {
            return Trip.route(from: station, to: homeStation)
        }
        return homeTrip(from: station, favorite: home)
    }

    /// Stations offered by the widget's station picker: favorites first (favorite order), then
    /// every other station, deduplicated, Grove St excluded. `.toStation` keeps stations served
    /// from Grove St, `.fromStation` those serving Grove St; `nil` (mode unknown) keeps either.
    /// (Catalog connectivity is currently symmetric, but the modes stay distinct.)
    public static func widgetStationOptions(direction: WidgetStationDirection?, favorites: [FavoriteStation]) -> [StationCode] {
        func isValid(_ code: StationCode) -> Bool {
            let to = !StationCatalog.lines(serving: homeStation, to: code).isEmpty
            let from = !StationCatalog.lines(serving: code, to: homeStation).isEmpty
            switch direction {
            case .to: return to
            case .from: return from
            case nil: return to || from
            }
        }
        var seen: Set<StationCode> = []
        return (favorites.map(\.station) + StationCatalog.all.map(\.code))
            .filter { $0 != homeStation && isValid($0) && seen.insert($0).inserted }
    }

    /// The closest station to `location`.
    public static func nearestStation(to location: CLLocation) -> StationCode? {
        StationCatalog.stations(nearest: location).first?.station.code
    }

    /// The default trip: the smart trip for the nearest station with a location;
    /// without one, `lastTrip`, else Grove St → 33rd St.
    public static func defaultTrip(location: CLLocation?, lastTrip: Trip?) -> Trip {
        defaultTrip(location: location, lastTrip: lastTrip, favorites: [])
    }

    /// Favorites-aware default trip; `lastTrip` still wins when there is no location, and
    /// without either the smart trip at Grove St applies.
    public static func defaultTrip(location: CLLocation?, lastTrip: Trip?, favorites: [FavoriteStation]) -> Trip {
        guard let location else { return lastTrip ?? smartTrip(nearest: nil, favorites: favorites) }
        return smartTrip(nearest: nearestStation(to: location), favorites: favorites)
    }

    /// The two one-tap destinations for the direction control:
    /// 1. Directly reachable favorites come first, in the user's favorite order (up to 2 slots).
    /// 2. Any remaining slots are filled with smart picks: at Grove St `33rd St` then `WTC`;
    ///    elsewhere `Home` (Grove St), then `33rd St`, then `WTC`, then the station's first
    ///    reachable terminus / stop option.
    /// Always returns two distinct stations ≠ `origin`, both directly reachable on one line.
    public static func quickDestinations(
        from origin: StationCode,
        favorites: [FavoriteStation] = []
    ) -> [StationCode] {
        var result: [StationCode] = []

        for favorite in favorites where result.count < 2 {
            if favorite.reachability(from: origin) == .reachable, !result.contains(favorite.station) {
                result.append(favorite.station)
            }
        }

        let smartPicks: [StationCode] = origin == homeStation
            ? [.thirtyThirdStreet, .worldTradeCenter]
            : [homeStation, .thirtyThirdStreet, .worldTradeCenter]
        for candidate in smartPicks where result.count < 2 {
            if candidate != origin,
               !result.contains(candidate),
               !StationCatalog.lines(serving: origin, to: candidate).isEmpty {
                result.append(candidate)
            }
        }

        if result.count < 2 {
            let options = StationCatalog.destinationOptions(from: origin)
            for option in options.termini + options.otherStops where result.count < 2 {
                if option.destination != origin, !result.contains(option.destination) {
                    result.append(option.destination)
                }
            }
        }

        return result
    }

    /// `preferring` if it is reachable on one line from `origin`, else the first terminus option
    /// (`toNY` ends first, in `PATHLine.allCases` order).
    public static func defaultDestination(from origin: StationCode, preferring: StationCode? = nil) -> StationCode {
        if let preferring, !StationCatalog.lines(serving: origin, to: preferring).isEmpty {
            return preferring
        }
        let options = StationCatalog.destinationOptions(from: origin)
        // Every station is on at least one line with another station; enforced by tests.
        return (options.termini.first ?? options.otherStops.first)!.destination
    }

    /// Trips for the Live Activity intents and App Shortcuts, derived from the user's favorite
    /// destination stations (using their nicknames where set) plus the core commute routes.
    public static func suggestedTrips(
        favorites: [FavoriteStation],
        lastNearestStation: StationCode? = nil
    ) -> [Trip] {
        var result: [Trip] = []
        var seen: Set<String> = []

        func append(_ trip: Trip) {
            guard seen.insert(trip.id).inserted else { return }
            result.append(trip)
        }

        let homeShort = StationCatalog.station(homeStation).shortName

        // Trips from Home (Grove St) to each reachable favorite, carrying its nickname.
        for favorite in favorites where favorite.station != homeStation {
            guard favorite.isReachable(from: homeStation) else { continue }
            let name = favorite.nickname.map { "\(homeShort) → \($0)" }
            append(Trip(origin: homeStation, destination: favorite.station, name: name))
        }

        // Going home from Work (23rd St → Grove St): show a custom Grove St nickname when Home
        // was renamed (e.g. "23rd St → Apartment"), while keeping "Going home" for default Home.
        if let homeFavorite = favorites.first(where: { $0.station == homeStation }) {
            append(homeTrip(from: workStation, favorite: homeFavorite))
        }

        // If the rider was last near another station, offer a one-tap trip to each reachable favorite.
        if let origin = lastNearestStation, origin != homeStation {
            let originShort = StationCatalog.station(origin).shortName
            for favorite in favorites where favorite.station != origin {
                guard favorite.isReachable(from: origin) else { continue }
                if favorite.station == homeStation {
                    append(homeTrip(from: origin, favorite: favorite))
                } else {
                    let name = favorite.nickname.map { "\(originShort) → \($0)" }
                    append(Trip(origin: origin, destination: favorite.station, name: name))
                }
            }
        }

        // Always keep the core commute routes available even if favorites are customised.
        for preset in Trip.presets {
            append(preset)
        }

        return result
    }

    private static func homeTrip(from origin: StationCode, favorite: FavoriteStation) -> Trip {
        let originShort = StationCatalog.station(origin).shortName
        if origin == workStation {
            if let nickname = favorite.nickname,
               nickname.caseInsensitiveCompare(FavoriteStation.home.nickname ?? "Home") != .orderedSame {
                return Trip(origin: origin, destination: homeStation, name: "\(originShort) → \(nickname)")
            }
            return .goingHome
        }
        let name = favorite.nickname.map { "\(originShort) → \($0)" }
        return Trip(origin: origin, destination: homeStation, name: name)
    }
}
