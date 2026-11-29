import Foundation
import Testing
@testable import PATHKit

@MainActor
@Suite("Favorite stations")
struct FavoriteStationTests {
    private func makeStore() -> TripStore {
        let suite = "PATHKitTests.FavoriteStation.\(UUID().uuidString)"
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        return TripStore(suiteName: suite)
    }

    private func makeModel(store: TripStore? = nil) -> BoardModel {
        BoardModel(store: store ?? makeStore()) { throw URLError(.notConnectedToInternet) }
    }

    @Test func seedsHomeAndWorkDefaults() {
        let store = makeStore()
        #expect(store.favoriteStations == [
            FavoriteStation(station: .groveStreet, nickname: "Home"),
            FavoriteStation(station: .twentyThirdStreet, nickname: "Work"),
        ])
        store.favoriteStations = []
        #expect(store.favoriteStations.isEmpty)
    }

    @Test func codableRoundTrip() throws {
        let items = [
            FavoriteStation(station: .groveStreet, nickname: "Home"),
            FavoriteStation(station: .worldTradeCenter, nickname: nil),
        ]
        let decoded = try JSONDecoder().decode([FavoriteStation].self, from: JSONEncoder().encode(items))
        #expect(decoded == items)
    }

    @Test func nicknameSanitizationAndTruncation() {
        #expect(FavoriteStation.sanitized("  Work  ") == "Work")
        #expect(FavoriteStation.sanitized("   ") == nil)
        #expect(FavoriteStation.sanitized(String(repeating: "a", count: 50))?.count == FavoriteStation.maxNicknameLength)
        #expect(FavoriteStation(station: .twentyThirdStreet, nickname: "Work").displayName == "Work")
        #expect(FavoriteStation(station: .worldTradeCenter, nickname: nil).displayName == "WTC")
        #expect(FavoriteStation(station: .worldTradeCenter, nickname: "   ").displayName == "WTC")
    }

    // MARK: Migration

    private func defaults(for store: TripStore) throws -> UserDefaults {
        try #require(UserDefaults(suiteName: store.suiteName))
    }

    @Test func migratesLegacyRouteFavoritesAndPreservesImplicitWorkDefault() throws {
        let store = makeStore()
        let defaults = try defaults(for: store)
        let legacyTrips: [Trip] = [
            .groveTo33rd,
            .groveToWTC,
            .goingHome, // 23rd → Grove St, named "Going home"
            Trip(origin: .hoboken, destination: .worldTradeCenter, name: "Downtown"),
        ]
        defaults.set(try JSONEncoder().encode(legacyTrips), forKey: TripStore.legacyFavoritesKey)

        // When legacy stationPresets key is absent, the previous app defaulted to Work = 23rd St.
        #expect(store.favoriteStations == [
            FavoriteStation(station: .twentyThirdStreet, nickname: "Work"),
            FavoriteStation(station: .thirtyThirdStreet, nickname: nil),
            FavoriteStation(station: .worldTradeCenter, nickname: "Downtown"),
            FavoriteStation(station: .groveStreet, nickname: "Going home"),
        ])
    }

    @Test func respectsExplicitlyEmptyLegacyStationPresets() throws {
        let store = makeStore()
        let defaults = try defaults(for: store)
        defaults.set(try JSONEncoder().encode(Trip.presets), forKey: TripStore.legacyFavoritesKey)
        defaults.set(
            try JSONEncoder().encode([FavoriteStation.LegacyStationPreset]()),
            forKey: TripStore.legacyStationPresetsKey
        )

        #expect(store.favoriteStations == [
            FavoriteStation(station: .thirtyThirdStreet, nickname: nil),
            FavoriteStation(station: .worldTradeCenter, nickname: nil),
            FavoriteStation(station: .groveStreet, nickname: "Going home"),
        ])
    }

    @Test func migratesAndMergesLegacyRouteFavoritesAndStationPresetsWithoutLosingNicknames() throws {
        let store = makeStore()
        let defaults = try defaults(for: store)
        let legacyTrips: [Trip] = [
            .groveTo33rd,
            .groveToWTC,
            .goingHome,
            Trip(origin: .hoboken, destination: .twentyThirdStreet, name: "Midtown"),
        ]
        let legacyPresets: [FavoriteStation.LegacyStationPreset] = [
            .init(name: "Work", destination: .twentyThirdStreet),
            .init(name: "Home", destination: .groveStreet),
            .init(name: "Gym", destination: .hoboken),
        ]
        defaults.set(try JSONEncoder().encode(legacyTrips), forKey: TripStore.legacyFavoritesKey)
        defaults.set(try JSONEncoder().encode(legacyPresets), forKey: TripStore.legacyStationPresetsKey)

        // Presets come first and keep their nicknames; route destinations merge in deduped by station.
        #expect(store.favoriteStations == [
            FavoriteStation(station: .twentyThirdStreet, nickname: "Work"),
            FavoriteStation(station: .groveStreet, nickname: "Home"),
            FavoriteStation(station: .hoboken, nickname: "Gym"),
            FavoriteStation(station: .thirtyThirdStreet, nickname: nil),
            FavoriteStation(station: .worldTradeCenter, nickname: nil),
        ])

        // Calling migrateLegacyInPlaceIfNeeded persists the merged list so future reads use the new key.
        store.migrateLegacyInPlaceIfNeeded()
        #expect(store.hasSavedFavoriteStations)
        #expect(store.favoriteStations.count == 5)
    }

    @Test func respectsIntentionallyEmptyLegacyLists() throws {
        let store = makeStore()
        let defaults = try defaults(for: store)
        defaults.set(try JSONEncoder().encode([Trip]()), forKey: TripStore.legacyFavoritesKey)
        defaults.set(
            try JSONEncoder().encode([FavoriteStation.LegacyStationPreset]()),
            forKey: TripStore.legacyStationPresetsKey
        )
        #expect(store.favoriteStations.isEmpty)
    }

    // MARK: Reachability and CRUD on BoardModel

    @Test func reachabilityDistinguishesCurrentStationReachableAndNoDirectTrain() {
        let model = makeModel()

        // At Grove St: Home is here, Work is directly reachable.
        model.selectStation(.groveStreet)
        #expect(model.reachability(of: .home) == .currentStation)
        #expect(!model.isReachable(.home))
        #expect(model.reachability(of: .work) == .reachable)
        #expect(model.isReachable(.work))

        // At 23rd St: Work is here, Home is directly reachable, WTC has no direct train.
        model.selectStation(.twentyThirdStreet)
        #expect(model.reachability(of: .work) == .currentStation)
        #expect(model.reachability(of: .home) == .reachable)
        #expect(model.reachability(of: FavoriteStation(station: .worldTradeCenter)) == .noDirectTrain)

        // At Newark, Harrison, and WTC: Home is directly reachable, Work has no direct train.
        for station in [StationCode.newark, .harrison, .worldTradeCenter] {
            model.selectStation(station)
            #expect(model.reachability(of: .home) == .reachable)
            #expect(model.reachability(of: .work) == .noDirectTrain)
            #expect(!model.isReachable(.work))
        }
    }

    @Test func addRenameReorderAndRemovePersist() {
        let store = makeStore()
        let model = makeModel(store: store)

        model.addFavorite(.worldTradeCenter, nickname: "  Downtown  ")
        #expect(model.isFavorite(.worldTradeCenter))
        #expect(model.favorites.map(\.station) == [.groveStreet, .twentyThirdStreet, .worldTradeCenter])
        #expect(model.favorite(for: .worldTradeCenter)?.nickname == "Downtown")
        #expect(store.favoriteStations == model.favorites)

        // Blank nickname clears it back to station name.
        model.renameFavorite(.worldTradeCenter, nickname: "   ")
        #expect(model.favorite(for: .worldTradeCenter)?.nickname == nil)
        #expect(model.favorite(for: .worldTradeCenter)?.displayName == "WTC")

        // Reorder WTC to the top and verify persistence.
        model.moveFavorites(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(model.favorites.map(\.station) == [.worldTradeCenter, .groveStreet, .twentyThirdStreet])
        #expect(makeModel(store: store).favorites.map(\.station) == [.worldTradeCenter, .groveStreet, .twentyThirdStreet])

        model.removeFavorite(.worldTradeCenter)
        #expect(!model.isFavorite(.worldTradeCenter))
        #expect(makeModel(store: store).favorites == FavoriteStation.defaults)
    }

    // MARK: Quick destinations & suggested trips

    @Test func quickDestinationsPutReachableFavoritesFirstThenSmartPicks() {
        let defaults = FavoriteStation.defaults // Home (GRV), Work (23S)

        // At Grove St: Home is current station ("You're here"), Work is reachable → [Work, 33rd St].
        // Smart default trip stays Grove St → 33rd St.
        #expect(TripPlanner.quickDestinations(from: .groveStreet, favorites: defaults) == [.twentyThirdStreet, .thirtyThirdStreet])
        #expect(TripPlanner.smartTrip(nearest: .groveStreet) == .groveTo33rd)

        // At 23rd St: Work is current station, Home is reachable → [Home, 33rd St].
        #expect(TripPlanner.quickDestinations(from: .twentyThirdStreet, favorites: defaults) == [.groveStreet, .thirtyThirdStreet])

        // At Newport, Hoboken, Journal Square: both Home and Work are directly reachable → [Home, Work].
        #expect(TripPlanner.quickDestinations(from: .newport, favorites: defaults) == [.groveStreet, .twentyThirdStreet])
        #expect(TripPlanner.quickDestinations(from: .hoboken, favorites: defaults) == [.groveStreet, .twentyThirdStreet])
        #expect(TripPlanner.quickDestinations(from: .journalSquare, favorites: defaults) == [.groveStreet, .twentyThirdStreet])

        // At Newark and Harrison: Work has no direct train → [Home, WTC].
        #expect(TripPlanner.quickDestinations(from: .newark, favorites: defaults) == [.groveStreet, .worldTradeCenter])
        #expect(TripPlanner.quickDestinations(from: .harrison, favorites: defaults) == [.groveStreet, .worldTradeCenter])

        // At WTC: Work has no direct train → [Home, Newark].
        #expect(TripPlanner.quickDestinations(from: .worldTradeCenter, favorites: defaults) == [.groveStreet, .newark])

        // Favorite order controls which 2 reachable favorites take the 2 quick-pick slots.
        let withWTC = defaults + [FavoriteStation(station: .worldTradeCenter, nickname: "Downtown")]
        #expect(TripPlanner.quickDestinations(from: .groveStreet, favorites: withWTC) == [.twentyThirdStreet, .worldTradeCenter])
        let wtcFirst = [FavoriteStation(station: .worldTradeCenter, nickname: "Downtown")] + defaults
        #expect(TripPlanner.quickDestinations(from: .groveStreet, favorites: wtcFirst) == [.worldTradeCenter, .twentyThirdStreet])

        // With no favorites, falls back to smart picks.
        #expect(TripPlanner.quickDestinations(from: .groveStreet, favorites: []) == [.thirtyThirdStreet, .worldTradeCenter])
        #expect(TripPlanner.quickDestinations(from: .twentyThirdStreet, favorites: []) == [.groveStreet, .thirtyThirdStreet])

        // Every station always gets 2 distinct, directly reachable destinations != origin.
        for station in StationCode.allCases {
            let quick = TripPlanner.quickDestinations(from: station, favorites: defaults)
            #expect(quick.count == 2)
            #expect(Set(quick).count == 2)
            for destination in quick {
                #expect(destination != station)
                #expect(!StationCatalog.lines(serving: station, to: destination).isEmpty)
            }
        }
    }

    @Test func suggestedTripsIncludeFavoriteNicknamesAndCorePresets() {
        let trips = TripPlanner.suggestedTrips(
            favorites: FavoriteStation.defaults + [FavoriteStation(station: .worldTradeCenter, nickname: "Downtown")],
            lastNearestStation: .newport
        )
        #expect(trips.contains { $0.origin == .groveStreet && $0.destination == .twentyThirdStreet && $0.title == "Grove St → Work" })
        #expect(trips.contains { $0.origin == .groveStreet && $0.destination == .worldTradeCenter && $0.title == "Grove St → Downtown" })
        #expect(trips.contains { $0.origin == .newport && $0.destination == .twentyThirdStreet && $0.title == "Newport → Work" })
        #expect(trips.contains { $0.origin == .newport && $0.destination == .groveStreet && $0.title == "Newport → Home" })
        #expect(trips.contains(.goingHome))
        #expect(trips.contains(.groveTo33rd))
    }
}
