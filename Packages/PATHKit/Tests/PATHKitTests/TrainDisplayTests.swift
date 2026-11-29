import Foundation
import Testing

@testable import PATHKit

struct TrainDisplayTests {
    private func train(target: StationCode?, headsign: String, line: PATHLine?) -> TrainArrival {
        TrainArrival(
            station: .twentyThirdStreet,
            direction: .toNJ,
            target: target,
            headsign: headsign,
            line: line,
            lineColors: [],
            arrival: Date(timeIntervalSince1970: 1_000),
            arrivalTimeMessage: "",
            lastUpdated: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func displayHeadsignPrefersTargetStation() {
        let train = train(target: .journalSquare, headsign: "Journal Square via Hoboken", line: .journalSquare33rdViaHoboken)
        #expect(train.displayHeadsign == "Journal Square")
    }

    @Test func displayHeadsignStripsViaWithoutTarget() {
        let train = train(target: nil, headsign: "Journal Square via Hoboken", line: .journalSquare33rdViaHoboken)
        #expect(train.displayHeadsign == "Journal Square")
    }

    @Test func ordinaryAndEmptyHeadsignsRemainReadable() {
        #expect(train(target: nil, headsign: "World Trade Center", line: .newarkWTC).displayHeadsign == "World Trade Center")
        #expect(train(target: nil, headsign: "", line: nil).displayHeadsign == "PATH train")
    }

    @Test func viaHobokenLineDetailSplitsQualifier() {
        let detail = train(target: .journalSquare, headsign: "Journal Square via Hoboken", line: .journalSquare33rdViaHoboken).lineDetail
        #expect(detail.primary == "Journal Square–33rd St")
        #expect(detail.secondary == "via Hoboken")
    }

    @Test func ordinaryLineDetailStaysOneLine() {
        let detail = train(target: .thirtyThirdStreet, headsign: "33rd Street", line: .journalSquare33rd).lineDetail
        #expect(detail.primary == "Journal Square–33rd St")
        #expect(detail.secondary == nil)
        #expect(train(target: nil, headsign: "Not in service", line: nil).lineDetail.primary == "PATH")
    }
}
