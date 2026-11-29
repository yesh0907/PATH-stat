import CoreLocation
import Foundation
import Observation
import os

/// State for the main screen: the selected trip, the latest feed snapshot, and favourite stations.
@MainActor
@Observable
public final class BoardModel {
    public typealias Fetch = @Sendable () async throws -> PATHSnapshot

    public private(set) var trip: Trip
    public private(set) var snapshot: PATHSnapshot?
    public private(set) var errorMessage: String?
    public private(set) var isLoading = false
    /// When the current `snapshot` was fetched.
    public private(set) var lastFetchAt: Date?
    public private(set) var favorites: [FavoriteStation]
    /// Set when a favourite destination can't be reached directly from the current origin;
    /// cleared by the next trip change.
    public private(set) var favoriteMessage: String?

    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let store: TripStore
    @ObservationIgnored private let scheduleRepository: ScheduleRepository?
    private var schedule: TrainSchedule?
    /// Set once the user picks a trip/station/destination this session.
    @ObservationIgnored private var hasManualSelection = false
    /// The fetch every concurrent `refresh()` caller shares.
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "com.yesh0907.PATHStat", category: "feed")

    /// - Parameter initialSnapshot: shown before the first fetch (e.g. data from an earlier
    ///   session); sets `lastFetchAt` to its `fetchedAt`.
    public init(
        store: TripStore = TripStore(),
        initialSnapshot: PATHSnapshot? = nil,
        initialSchedule: TrainSchedule? = nil,
        scheduleRepository: ScheduleRepository? = nil,
        fetch: @escaping Fetch = { try await PATHClient().fetchSnapshot() }
    ) {
        store.migrateLegacyInPlaceIfNeeded()
        self.store = store
        self.fetch = fetch
        favorites = store.favoriteStations
        trip = TripPlanner.defaultTrip(location: nil, lastTrip: store.lastTrip)
        snapshot = initialSnapshot
        lastFetchAt = initialSnapshot?.fetchedAt
        schedule = initialSchedule
        self.scheduleRepository = scheduleRepository
    }

    // MARK: Board

    public func board(now: Date) -> DepartureBoard? {
        board(toward: trip.destination, now: now)
    }

    public func board(toward destination: StationCode, now: Date) -> DepartureBoard? {
        snapshot?.departures(at: trip.origin, toward: destination, now: now)
    }

    public func nextScheduledDeparture(now: Date) -> Date? {
        nextScheduledDeparture(toward: trip.destination, now: now)
    }

    public func nextScheduledDeparture(toward destination: StationCode, now: Date) -> Date? {
        guard let schedule else { return nil }
        let live = board(toward: destination, now: now)
        guard live?.trains.isEmpty ?? (errorMessage != nil) else { return nil }
        return schedule.nextDeparture(for: Trip.route(from: trip.origin, to: destination), after: now)
    }

    public func refreshSchedule() async {
        guard let scheduleRepository else { return }
        if schedule == nil { schedule = await scheduleRepository.cachedSchedule() }
        schedule = await scheduleRepository.refresh()
    }

    public var destinationOptions: (termini: [DestinationOption], otherStops: [DestinationOption]) {
        StationCatalog.destinationOptions(from: trip.origin)
    }

    /// The two one-tap destinations for the direction control on the main screen.
    public var quickDestinations: [StationCode] {
        TripPlanner.quickDestinations(from: trip.origin, favorites: favorites)
    }

    /// Fetches the feed. The fetch is trip-independent, so concurrent callers (refresh loop,
    /// pull-to-refresh, Retry) share one in-flight fetch. Cancelling a caller doesn't cancel
    /// the shared fetch; its result still lands.
    public func refresh() async {
        if let inFlight {
            await inFlight.value
            return
        }
        isLoading = true
        let task = Task { @MainActor in
            await self.performFetch()
            // Cleared here, not by the caller, so only the completed fetch resets the state.
            self.inFlight = nil
            self.isLoading = false
        }
        inFlight = task
        await task.value
    }

    private func performFetch() async {
        do {
            let result = try await fetch()
            snapshot = result
            lastFetchAt = result.fetchedAt
            errorMessage = nil
        } catch is CancellationError {
            // A cancelled fetch is not a feed error.
        } catch {
            // Keep the previous snapshot visible; the offline banner flags its age.
            let pathError = PATHError.from(error)
            logger.error("Feed fetch failed: \(String(describing: pathError), privacy: .public)")
            errorMessage = pathError.errorDescription ?? "The PATH feed is unavailable."
        }
    }

    // MARK: Trip selection

    /// Shows `trip`. Manual selections are remembered as the last trip and stop the
    /// location-based default from overriding the user's choice this session; non-manual
    /// selections never touch the stored last trip.
    public func select(_ trip: Trip, manual: Bool) {
        self.trip = trip
        favoriteMessage = nil
        if manual {
            hasManualSelection = true
            store.lastTrip = trip
        }
    }

    /// Switches origin, keeping the destination when it's still reachable on one line.
    public func selectStation(_ station: StationCode) {
        let destination = TripPlanner.defaultDestination(from: station, preferring: trip.destination)
        select(Trip.route(from: station, to: destination), manual: true)
    }

    /// Switches destination. Ignores one not reachable on a single line from the origin
    /// (including the origin itself).
    public func selectDestination(_ destination: StationCode) {
        guard !StationCatalog.lines(serving: trip.origin, to: destination).isEmpty else { return }
        select(Trip.route(from: trip.origin, to: destination), manual: true)
    }

    /// Applies the smart default for `location` / `authorization`. Re-applied on every fresh
    /// fix and authorization change until the user makes a manual choice this session. Fixes
    /// come only from one-shot `requestLocation()` calls at launch and on returning to the
    /// foreground, so the trip doesn't thrash while the screen is in use.
    public func locationDidChange(_ location: CLLocation?, authorization: LocationAuthorization) {
        // Remember the nearest station on every fresh fix, even after a manual selection:
        // the widget's smart mode reads it when it can't get a fix of its own.
        if authorization == .authorized, let location {
            store.lastNearestStation = TripPlanner.nearestStation(to: location)
        }
        guard !hasManualSelection else { return }
        switch authorization {
        case .notDetermined:
            return
        case .authorized:
            guard let location else { return }
            select(TripPlanner.defaultTrip(location: location, lastTrip: store.lastTrip), manual: false)
        case .denied:
            select(TripPlanner.defaultTrip(location: nil, lastTrip: store.lastTrip), manual: false)
        }
    }

    // MARK: Favourite stations

    public func isFavorite(_ station: StationCode) -> Bool {
        favorites.contains { $0.station == station }
    }

    public func favorite(for station: StationCode) -> FavoriteStation? {
        favorites.first { $0.station == station }
    }

    public var isCurrentDestinationFavorite: Bool {
        isFavorite(trip.destination)
    }

    /// Whether `favorite` has direct service from the current origin (and isn't the origin itself).
    public func isReachable(_ favorite: FavoriteStation) -> Bool {
        favorite.station != trip.origin && favorite.isReachable(from: trip.origin)
    }

    /// "No direct service from Newark to 23rd St".
    public func unavailableMessage(for favorite: FavoriteStation) -> String {
        let from = StationCatalog.station(trip.origin).shortName
        let to = StationCatalog.station(favorite.station).shortName
        return "No direct service from \(from) to \(to)"
    }

    /// Rides from the current origin toward `favorite.station` when one line serves it.
    /// Does nothing when already at `favorite.station`; sets `favoriteMessage` when no single
    /// line connects them.
    public func selectFavorite(_ favorite: FavoriteStation) {
        guard favorite.station != trip.origin else { return }
        guard favorite.isReachable(from: trip.origin) else {
            favoriteMessage = unavailableMessage(for: favorite)
            return
        }
        select(Trip.route(from: trip.origin, to: favorite.station), manual: true)
    }

    /// Toggles the current destination in `favorites`.
    public func toggleCurrentDestinationFavorite() {
        toggleFavorite(trip.destination)
    }

    /// Toggles `station` in `favorites`.
    public func toggleFavorite(_ station: StationCode) {
        if isFavorite(station) {
            removeFavorite(station)
        } else {
            addFavorite(station)
        }
    }

    /// Adds `station` to `favorites` with an optional nickname, or updates its nickname if already saved.
    public func addFavorite(_ station: StationCode, nickname: String? = nil) {
        let entry = FavoriteStation(station: station, nickname: nickname)
        if let index = favorites.firstIndex(where: { $0.station == station }) {
            if nickname != nil {
                favorites[index].nickname = entry.nickname
                store.favoriteStations = favorites
            }
            return
        }
        favorites.append(entry)
        store.favoriteStations = favorites
    }

    /// Updates the nickname for a saved station (blank clears the nickname).
    public func renameFavorite(_ station: StationCode, nickname: String) {
        guard let index = favorites.firstIndex(where: { $0.station == station }) else { return }
        favorites[index].nickname = FavoriteStation.sanitized(nickname)
        store.favoriteStations = favorites
    }

    public func removeFavorite(_ station: StationCode) {
        favorites.removeAll { $0.station == station }
        store.favoriteStations = favorites
    }
}
