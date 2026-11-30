import CoreLocation
import Foundation

/// Picks which trip to show when the app opens and which destinations appear in quick picks.
public enum TripPlanner {
    public static let homeStation: StationCode = .groveStreet
    public static let workStation: StationCode = .twentyThirdStreet

    /// The smart trip for a rider whose nearest station is `nearest`: at (or without) Grove St
    /// the commute preset Grove St → 33rd St; everywhere else the way home — every station
    /// reaches Grove St on one line. 23rd St → Grove St keeps the "Going home" preset name.
    public static func smartTrip(nearest: StationCode?) -> Trip {
        guard let nearest, nearest != homeStation else { return .groveTo33rd }
        return Trip.route(from: nearest, to: homeStation)
    }

    /// The closest station to `location`.
    public static func nearestStation(to location: CLLocation) -> StationCode? {
        StationCatalog.stations(nearest: location).first?.station.code
    }

    /// The default trip: the smart trip for the nearest station with a location;
    /// without one, `lastTrip`, else Grove St → 33rd St.
    public static func defaultTrip(location: CLLocation?, lastTrip: Trip?) -> Trip {
        guard let location else { return lastTrip ?? .groveTo33rd }
        return smartTrip(nearest: nearestStation(to: location))
    }

    /// The two one-tap destinations for the direction control:
    /// 1. Directly reachable favourites come first, in the user's favourite order (up to 2 slots).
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

    /// Trips for widget configuration and App Shortcuts, derived from the user's favourite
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

        // Trips from Home (Grove St) to each reachable favourite, carrying its nickname.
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

        // If the rider was last near another station, offer a one-tap trip to each reachable favourite.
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

        // Always keep the core commute routes available even if favourites are customised.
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
