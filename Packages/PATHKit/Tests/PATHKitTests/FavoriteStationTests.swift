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

    @Test func migratesLegacyRouteFavoritesByDestinationKeepingNicknames() throws {
        let store = makeStore()
        let defaults = try defaults(for: store)
        let legacyTrips: [Trip] = [
            .groveTo33rd,
            .groveToWTC,
            .goingHome, // 23rd → Grove St, named "Going home"
            Trip(origin: .hoboken, destination: .worldTradeCenter, name: "Downtown"),
        ]
        defaults.set(try JSONEncoder().encode(legacyTrips), forKey: TripStore.legacyFavoritesKey)

        #expect(store.favoriteStations == [
            FavoriteStation(station: .thirtyThirdStreet, nickname: nil),
            FavoriteStation(station: .worldTradeCenter, nickname: "Downtown"),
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

    @Test func respectsIntentionallyEmptyLegacyRouteFavorites() throws {
        let store = makeStore()
        let defaults = try defaults(for: store)
        defaults.set(try JSONEncoder().encode([Trip]()), forKey: TripStore.legacyFavoritesKey)
        #expect(store.favoriteStations.isEmpty)
    }

    // MARK: Selection and CRUD on BoardModel

    @Test func selectingFavoriteRoutesFromCurrentOrigin() {
        let model = makeModel()
        model.selectStation(.newport)
        model.selectFavorite(.work)
        #expect(model.trip.origin == .newport)
        #expect(model.trip.destination == .twentyThirdStreet)
        #expect(model.favoriteMessage == nil)
    }

    @Test func selectingHomeFromTwentyThirdKeepsGoingHomeTitle() {
        let model = makeModel()
        model.selectStation(.twentyThirdStreet)
        model.selectFavorite(.home)
        #expect(model.trip == .goingHome)
        #expect(model.trip.title == "Going home")
    }

    @Test func selectingCurrentStationDoesNothing() {
        let model = makeModel()
        model.selectStation(.groveStreet)
        let before = model.trip
        #expect(!model.isReachable(.home))
        model.selectFavorite(.home)
        #expect(model.trip == before)
        #expect(model.favoriteMessage == nil)
    }

    @Test func selectingUnreachableFavoriteSetsMessageAndKeepsTrip() {
        let model = makeModel()
        model.selectStation(.newark)
        let before = model.trip
        #expect(!model.isReachable(.work))
        model.selectFavorite(.work)
        #expect(model.trip == before)
        #expect(model.favoriteMessage == "No direct service from Newark to 23rd St")
        model.selectDestination(.worldTradeCenter)
        #expect(model.favoriteMessage == nil)
    }

    @Test func addRenameToggleAndRemovePersist() {
        let store = makeStore()
        let model = makeModel(store: store)
        model.selectStation(.groveStreet)
        model.selectDestination(.worldTradeCenter)
        #expect(!model.isCurrentDestinationFavorite)

        model.toggleCurrentDestinationFavorite()
        #expect(model.isCurrentDestinationFavorite)
        #expect(model.favorites.map(\.station) == [.groveStreet, .twentyThirdStreet, .worldTradeCenter])

        model.renameFavorite(.worldTradeCenter, nickname: "  Downtown  ")
        #expect(model.favorite(for: .worldTradeCenter)?.nickname == "Downtown")
        #expect(store.favoriteStations == model.favorites)

        // Blank nickname clears it back to station name.
        model.renameFavorite(.worldTradeCenter, nickname: "   ")
        #expect(model.favorite(for: .worldTradeCenter)?.nickname == nil)
        #expect(model.favorite(for: .worldTradeCenter)?.displayName == "WTC")

        model.removeFavorite(.worldTradeCenter)
        #expect(!model.isCurrentDestinationFavorite)
        #expect(makeModel(store: store).favorites == FavoriteStation.defaults)
    }

    // MARK: Quick destinations & suggested trips

    @Test func quickDestinationsIntegrateFavoritesSensibly() {
        let defaults = FavoriteStation.defaults // Home (GRV), Work (23S)
        // At Grove St: smart destination 33rd St + WTC (23rd St shares the exact same line set as 33rd St).
        #expect(TripPlanner.quickDestinations(from: .groveStreet, favorites: defaults) == [.thirtyThirdStreet, .worldTradeCenter])
        // At Grove St with a favourite on another branch (e.g. Hoboken or Newark), pick it as slot 2.
        let withNewark = defaults + [FavoriteStation(station: .newark, nickname: "Airport")]
        #expect(TripPlanner.quickDestinations(from: .groveStreet, favorites: withNewark) == [.thirtyThirdStreet, .newark])
        // Elsewhere: Home first, then Work when directly reachable.
        #expect(TripPlanner.quickDestinations(from: .newport, favorites: defaults) == [.groveStreet, .twentyThirdStreet])
        #expect(TripPlanner.quickDestinations(from: .hoboken, favorites: defaults) == [.groveStreet, .twentyThirdStreet])
        #expect(TripPlanner.quickDestinations(from: .journalSquare, favorites: defaults) == [.groveStreet, .twentyThirdStreet])
        // At 23rd St (at Work): Home first, then 33rd St.
        #expect(TripPlanner.quickDestinations(from: .twentyThirdStreet, favorites: defaults) == [.groveStreet, .thirtyThirdStreet])
        // At Newark (Work not directly reachable): Home first, then WTC.
        #expect(TripPlanner.quickDestinations(from: .newark, favorites: defaults) == [.groveStreet, .worldTradeCenter])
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
