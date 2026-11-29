import Foundation
import Testing
@testable import PATHKit

@MainActor
@Suite("Station presets")
struct StationPresetTests {
    private func makeStore() -> TripStore {
        let suite = "PATHKitTests.StationPreset.\(UUID().uuidString)"
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        return TripStore(suiteName: suite)
    }

    private func makeModel(store: TripStore? = nil) -> BoardModel {
        BoardModel(store: store ?? makeStore()) { throw URLError(.notConnectedToInternet) }
    }

    @Test func seedsWorkUntilSaved() {
        let store = makeStore()
        #expect(store.stationPresets == [StationPreset(name: "Work", destination: .twentyThirdStreet)])
        store.stationPresets = []
        #expect(store.stationPresets.isEmpty)
    }

    @Test func persistsIndependentlyFromFavorites() {
        let store = makeStore()
        let favorites = store.favorites
        store.stationPresets = [StationPreset(name: "Gym", destination: .hoboken)]
        #expect(store.favorites == favorites)
        store.favorites = []
        #expect(store.stationPresets == [StationPreset(name: "Gym", destination: .hoboken)])
    }

    @Test func codableRoundTrip() throws {
        let preset = StationPreset(name: "Work", destination: .twentyThirdStreet)
        let decoded = try JSONDecoder().decode(StationPreset.self, from: JSONEncoder().encode(preset))
        #expect(decoded == preset)
    }

    @Test func selectsDirectRouteFromCurrentOrigin() {
        let model = makeModel()
        model.selectStation(.hoboken)
        model.selectStationPreset(.work)
        #expect(model.trip.origin == .hoboken)
        #expect(model.trip.destination == .twentyThirdStreet)
        #expect(model.presetMessage == nil)
    }

    @Test func keepsNamedFavoriteRoute() {
        let model = makeModel()
        model.selectStation(.twentyThirdStreet)
        model.selectStationPreset(StationPreset(name: "Home", destination: .groveStreet))
        #expect(model.trip == .goingHome)
    }

    @Test func unreachableLeavesTripAndSetsMessage() {
        let model = makeModel()
        model.selectStation(.newark)
        let before = model.trip
        #expect(!model.isReachable(.work))
        model.selectStationPreset(.work)
        #expect(model.trip == before)
        #expect(model.presetMessage == "No direct service from Newark to 23rd St")
        model.selectDestination(.worldTradeCenter)
        #expect(model.presetMessage == nil)
    }

    @Test func sameStationIsUnreachable() {
        let model = makeModel()
        model.selectStation(.twentyThirdStreet)
        let before = model.trip
        model.selectStationPreset(.work)
        #expect(model.trip == before)
        #expect(model.presetMessage != nil)
    }

    @Test func saveReplaceAndRemove() {
        let store = makeStore()
        let model = makeModel(store: store)
        model.selectStation(.groveStreet)
        model.selectDestination(.worldTradeCenter)
        #expect(model.saveStationPreset(named: "  Office  "))
        #expect(model.stationPresets.map(\.name) == ["Work", "Office"])
        #expect(!model.saveStationPreset(named: "   "))

        model.selectDestination(.thirtyThirdStreet)
        #expect(model.saveStationPreset(named: "work"))
        #expect(model.stationPresets == [
            StationPreset(name: "work", destination: .thirtyThirdStreet),
            StationPreset(name: "Office", destination: .worldTradeCenter),
        ])
        #expect(store.stationPresets == model.stationPresets)

        model.removeStationPreset(model.stationPresets[0])
        #expect(store.stationPresets == [StationPreset(name: "Office", destination: .worldTradeCenter)])
        #expect(makeModel(store: store).stationPresets == store.stationPresets)
    }

    @Test func nameIsTruncated() {
        #expect(StationPreset.sanitized(String(repeating: "a", count: 50))?.count == StationPreset.maxNameLength)
    }
}
