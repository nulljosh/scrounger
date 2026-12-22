import XCTest
@testable import Scrounger

final class PlanTests: XCTestCase {
    func item(_ id: Int, _ price: Int?, gone: Bool? = nil) -> Listing {
        Listing(id: id, uuid: "u\(id)", title: "Couch \(id)", slug: nil, price: price, priceString: nil, postedDate: .now, location: nil, lat: nil, lon: nil, images: [], gone: gone)
    }

    func testOffersAndReminders() {
        var p = Plan(); p.offer = "$80"
        XCTAssertEqual(p.saves(on: 100), 20)
        XCTAssertNil(p.saves(on: 60)); XCTAssertNil(p.saves(on: nil))
        let now = Date(timeIntervalSince1970: 1_000_000)
        p.pickup = now.addingTimeInterval(7200)
        XCTAssertEqual(p.reminder(now: now), now.addingTimeInterval(3600))
        p.pickup = now.addingTimeInterval(600); XCTAssertNil(p.reminder(now: now))
        p.pickup = now.addingTimeInterval(7200); p.step = .bought; XCTAssertNil(p.reminder(now: now))
    }

    func testOnlyRealChangesAreWorthANotice() {
        var s = SavedSearch(filters: SearchFilters(query: "bike"), newest: .now), t = s
        t.fresh = 3
        let a = Alert.make(before: [item(1, 100), item(2, 50), item(3, 10)], after: [item(1, 80), item(2, 60), item(3, 10, gone: true)], searches: [s], now: [t])
        XCTAssertEqual(a.map(\.title), ["Price drop: now $80, was $100", "No longer for sale", "3 new posts"])
        s.fresh = 3
        XCTAssertTrue(Alert.make(before: [item(1, 80)], after: [item(1, 80)], searches: [s], now: [t]).isEmpty, "told once, not at every check")
    }
}
