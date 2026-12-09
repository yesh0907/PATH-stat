import Foundation
import Testing
@testable import PATHKit

@Suite("Realtime feed robustness")
struct MalformedFeedTests {
    private func message(seconds: Any = "120") -> [String: Any] {
        [
            "target": "33S", "secondsToArrival": seconds, "arrivalTimeMessage": "2 min",
            "lineColor": "FF9900", "headSign": "33rd Street",
            "lastUpdated": "2026-11-26T20:00:00.000000-05:00",
        ]
    }

    private func feed(_ results: [Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["results": results])
    }

    private func station(_ code: String = "GRV", destinations: Any) -> [String: Any] {
        ["consideredStation": code, "destinations": destinations]
    }

    private func trainCount(_ snapshot: PATHSnapshot) -> Int {
        snapshot.boards.values.flatMap(\.values).map(\.count).reduce(0, +)
    }

    private func parse(_ data: Data) throws -> PATHSnapshot {
        try PATHClient.parseSnapshot(data, fetchedAt: feedBase)
    }

    @Test(arguments: ["<html>", "[]", "42", "\"x\"", "{}", "{\"results\": {}}", "{\"results\": null}", "{\"results\": \"x\"}"])
    func invalidTopLevelThrows(_ body: String) {
        #expect(throws: PATHError.self) { try parse(Data(body.utf8)) }
    }

    @Test func numericSecondsAreAccepted() throws {
        let data = feed([station(destinations: [["label": "ToNY", "messages": [message(seconds: 120), message(seconds: 60.5)]]])])
        let snapshot = try parse(data)
        let trains = try #require(snapshot.boards[.groveStreet]?[.toNY])
        #expect(trains.map { $0.arrival.timeIntervalSince(feedBase) } == [60.5, 120])
    }

    @Test func badMessageIsSkippedNotFatal() throws {
        let data = feed([station(destinations: [[
            "label": "ToNY",
            "messages": [message(), ["secondsToArrival": ["x"]], 7, "x", NSNull(), message(seconds: true), message(seconds: "abc")],
        ]])])
        #expect(try trainCount(parse(data)) == 1)
    }

    @Test func wrongTypedScalarFieldsSkipMessages() throws {
        var wrongTarget = message()
        wrongTarget["target"] = 33
        var wrongArrivalText = message()
        wrongArrivalText["arrivalTimeMessage"] = 2
        var wrongColor = message()
        wrongColor["lineColor"] = 0xFF9900
        var wrongHeadSign = message()
        wrongHeadSign["headSign"] = false
        var wrongUpdated = message()
        wrongUpdated["lastUpdated"] = 1_764_151_200

        let data = feed([station(destinations: [[
            "label": "ToNY",
            "messages": [wrongTarget, wrongArrivalText, wrongColor, wrongHeadSign, wrongUpdated, message()],
        ]])])
        #expect(try trainCount(parse(data)) == 1)
    }

    @Test func nullOptionalFieldsAreAccepted() throws {
        var sparse = message()
        sparse["target"] = NSNull()
        sparse["arrivalTimeMessage"] = NSNull()
        sparse["lineColor"] = NSNull()
        sparse["headSign"] = NSNull()

        let data = feed([station(destinations: [["label": "ToNY", "messages": [sparse]]])])
        #expect(try trainCount(parse(data)) == 1)
    }

    @Test func messagesObjectSkipsOnlyThatDestination() throws {
        let data = feed([station(destinations: [
            ["label": "ToNJ", "messages": ["oops": 1]],
            ["label": "ToNY", "messages": [message()]],
        ])])
        let snapshot = try parse(data)
        #expect(snapshot.boards[.groveStreet]?[.toNJ] == nil)
        #expect(snapshot.boards[.groveStreet]?[.toNY]?.count == 1)
    }

    @Test func malformedStationsAndDestinationsAreSkipped() throws {
        let data = feed([
            station("GRV", destinations: "nope"),
            station("HOB", destinations: [1, "x", ["label": 5, "messages": [message()]], ["label": "ToNY", "messages": [message()]]]),
            ["consideredStation": 12, "destinations": []],
            "junk", 3, NSNull(),
            station("NWK", destinations: ["label": "ToNY"]),
        ])
        #expect(try trainCount(parse(data)) == 1)
    }
}
