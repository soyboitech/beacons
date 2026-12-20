import XCTest
@testable import Beacons

/// The contribution-window clock is a fixed 24-hour string. This pins the format against the
/// "h:mm a" DateFormatter the code shipped with until 2026-09-02 (which fails both assertions
/// with "2:05 PM" / "2:05 AM"). It does NOT exercise the device's 12/24-hour preference: the
/// AppleICUForce12HourTime / AppleICUForce24HourTime defaults are ignored by a DateFormatter
/// inside a simulator test process (checked 2026-09-03), so a clock() that kept "HH:mm" but lost
/// its en_US_POSIX pin would pass here and only misbehave on a phone with 12-hour time forced.
/// The pin lives in TimeBasisCopy.fixed, whose doc explains that rewrite. Android twin:
/// ClockTimeTextTest.
final class TimeBasisClockTests: XCTestCase {
    private func local(_ hour: Int, _ minute: Int) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 9; c.day = 2; c.hour = hour; c.minute = minute
        return Calendar.current.date(from: c)!
    }

    func testClockIsFixedTwentyFourHour() {
        XCTAssertEqual(TimeBasisCopy.clock(local(14, 5)), "14:05")
        XCTAssertEqual(TimeBasisCopy.clock(local(2, 5)), "02:05")
    }

    /// FAILS IF a sighting from another day reads as a bare clock, which would pass for today's.
    /// Android twin: ClockTimeTextTest.instantNamesTheDayOnceItIsNotToday.
    func testInstantNamesTheDayOnceItIsNotToday() {
        let seen = local(23, 50)   // Wed Sep 2
        let day: TimeInterval = 86_400
        XCTAssertEqual(TimeBasisCopy.instant(seen, now: seen + 60), "23:50:00")
        XCTAssertEqual(TimeBasisCopy.instant(seen, now: seen + 900), "Wed 23:50:00", "ten minutes, but past midnight")
        XCTAssertEqual(TimeBasisCopy.instant(seen, now: seen + 5 * day), "Wed 23:50:00")
        XCTAssertEqual(TimeBasisCopy.instant(seen, now: seen + 7 * day), "Sep 2, 23:50:00")
    }

    /// FAILS IF a Log row prints a derived time as a measured one, or a time it does not have.
    /// Android twin: LogRowSubtitleTest.theRowTimeSaysHowGoodItIs.
    func testLogRowTimeSaysHowGoodItIs() {
        let now = Date(), clock = TimeBasisCopy.instant(now)
        XCTAssertEqual(logRowTime(now, basis: .exact), "last seen \(clock)")
        XCTAssertEqual(logRowTime(now, basis: .reconstructed(precisionSec: 2)), "last seen ~\(clock)")
        XCTAssertEqual(logRowTime(now, basis: .bracketed(after: nil, before: now)),
                       "last seen before \(TimeBasisCopy.endpoint(now))")
        XCTAssertEqual(logRowTime(now, basis: .unknown), TimeBasisCopy.unknownValue)
        XCTAssertNil(logRowTime(nil, basis: .exact))
    }
}
