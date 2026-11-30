import CoreLocation
import Foundation

/// How a widget picks its trip, mirroring the widget's configuration options.
public enum WidgetTripChoice: Sendable, Hashable {
    /// The widget smart trip from the rider's location (`TripPlanner.widgetSmartTrip`).
    case smart
    /// Grove St → the station; nil when none was chosen.
    case toStation(StationCode?)
    /// The station → Grove St; nil when none was chosen.
    case fromStation(StationCode?)
}

/// Resolves a widget's configured trip. Pure: the caller supplies the location, if any.
public enum WidgetTripResolver {
    public struct Resolution: Sendable, Hashable {
        public let trip: Trip
        /// `.smart` was requested but no location or last nearest station was available;
        /// `trip` is the default smart trip.
        public let locationUnavailable: Bool
        /// The nearest station a fresh location fix produced, so the caller can persist it.
        /// Nil when no location was involved.
        public let nearestStation: StationCode?

        public init(trip: Trip, locationUnavailable: Bool = false, nearestStation: StationCode? = nil) {
            self.trip = trip
            self.locationUnavailable = locationUnavailable
            self.nearestStation = nearestStation
        }
    }

    /// - `smart`: `TripPlanner.widgetSmartTrip` for the nearest station with a location
    ///   (reporting it in `nearestStation`); without one but with a `lastNearestStation`, the
    ///   trip for it; with neither, the Grove St trip with `locationUnavailable`.
    /// - `toStation` / `fromStation`: the Grove St trip for the station, else the favorite-aware smart
    ///   routing trip at Grove St.
    public static func resolve(
        _ choice: WidgetTripChoice,
        location: CLLocation?,
        lastNearestStation: StationCode? = nil,
        favorites: [FavoriteStation]
    ) -> Resolution {
        switch choice {
        case .toStation(let station):
            return Resolution(trip: station.flatMap { TripPlanner.widgetToStationTrip($0, favorites: favorites) }
                ?? TripPlanner.widgetSmartTrip(nearest: nil, favorites: favorites))
        case .fromStation(let station):
            return Resolution(trip: station.flatMap { TripPlanner.widgetFromStationTrip($0, favorites: favorites) }
                ?? TripPlanner.widgetSmartTrip(nearest: nil, favorites: favorites))
        case .smart:
            if let location {
                let nearest = TripPlanner.nearestStation(to: location)
                return Resolution(trip: TripPlanner.widgetSmartTrip(nearest: nearest, favorites: favorites), nearestStation: nearest)
            }
            if let lastNearestStation {
                return Resolution(trip: TripPlanner.widgetSmartTrip(nearest: lastNearestStation, favorites: favorites))
            }
            return Resolution(
                trip: TripPlanner.widgetSmartTrip(nearest: nil, favorites: favorites),
                locationUnavailable: true
            )
        }
    }
}
