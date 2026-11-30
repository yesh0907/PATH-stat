import Testing

@testable import PATHKit

struct CountdownFormatTests {
    static let cases: [Case] = [
        Case(-30, "Due"), Case(0, "Due"), Case(0.9, "Due"), Case(1, "1s"), Case(45, "45s"),
        Case(59.9, "59s"), Case(60, "1m"), Case(61, "2m"), Case(445, "8m"), Case(3599, "1h 0m"),
        Case(3600, "1h 0m"), Case(3660, "1h 1m"), Case(3719, "1h 2m"), Case(45624, "12h 41m"),
    ]

    struct Case: Sendable {
        let seconds: Double
        let expected: String
        init(_ seconds: Double, _ expected: String) {
            self.seconds = seconds
            self.expected = expected
        }
    }

    @Test(arguments: cases)
    func compact(_ c: Case) {
        #expect(CountdownFormat.compact(c.seconds) == c.expected)
    }

    @Test(arguments: [
        Case(-30, "Due"), Case(0, "Due"), Case(0.9, "Due"), Case(1, "1m"), Case(45, "1m"),
        Case(59.9, "1m"), Case(60, "1m"), Case(61, "2m"), Case(445, "8m"), Case(3599, "1h 0m"),
        Case(3600, "1h 0m"), Case(3660, "1h 1m"), Case(3719, "1h 2m"), Case(45624, "12h 41m"),
    ])
    func compactMinutes(_ c: Case) {
        #expect(CountdownFormat.compactMinutes(c.seconds) == c.expected)
    }

    @Test func nonFiniteIsDue() {
        #expect(CountdownFormat.compact(.nan) == "Due")
        #expect(CountdownFormat.compact(.infinity) == "Due")
        #expect(CountdownFormat.compactMinutes(.nan) == "Due")
        #expect(CountdownFormat.compactMinutes(.infinity) == "Due")
    }
}
