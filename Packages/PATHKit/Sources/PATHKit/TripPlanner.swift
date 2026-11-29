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
    /// - At Grove St: 33rd St (matching the smart trip) plus the first reachable favourite on a
    ///   different branch/line set (e.g. WTC, Newark, Hoboken), falling back to WTC.
    /// - Elsewhere: Home (Grove St) first, plus the first reachable favourite (e.g. Work / 23rd St),
    ///   falling back to 33rd St, WTC, or the first terminus option.
    /// Always returns two distinct stations ≠ `origin`, both directly reachable on one line.
    public static func quickDestinations(
        from origin: StationCode,
        favorites: [FavoriteStation] = []
    ) -> [StationCode] {
        let reachableFavorites = favorites
            .map(\.station)
            .filter { $0 != origin && !StationCatalog.lines(serving: origin, to: $0).isEmpty }

        if origin == homeStation {
            let primary: StationCode = .thirtyThirdStreet
            let primaryLines = Set(StationCatalog.lines(serving: origin, to: primary))
            let second = reachableFavorites.first {
                $0 != primary && Set(StationCatalog.lines(serving: origin, to: $0)) != primaryLines
            } ?? .worldTradeCenter
            return [primary, second]
        }

        var result: [StationCode] = [homeStation]
        if let favorite = reachableFavorites.first(where: { !result.contains($0) }) {
            result.append(favorite)
        } else {
            let preferred: [StationCode] = [.thirtyThirdStreet, .worldTradeCenter]
            if let extra = preferred.first(where: {
                $0 != origin && !result.contains($0) && !StationCatalog.lines(serving: origin, to: $0).isEmpty
            }) {
                result.append(extra)
            } else if let fallback = StationCatalog.destinationOptions(from: origin).termini
                .map(\.destination)
                .first(where: { !result.contains($0) && $0 != origin }) {
                result.append(fallback)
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

        // Going home from Work (23rd St → Grove St) keeps its classic "Going home" name.
        if favorites.contains(where: { $0.station == homeStation }) {
            append(.goingHome)
        }

        // If the rider was last near another station, offer a one-tap trip to each reachable favourite.
        if let origin = lastNearestStation, origin != homeStation {
            let originShort = StationCatalog.station(origin).shortName
            for favorite in favorites where favorite.station != origin {
                guard favorite.isReachable(from: origin) else { continue }
                if origin == .twentyThirdStreet && favorite.station == homeStation {
                    append(.goingHome)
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
}
