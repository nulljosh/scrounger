import XCTest
@testable import Scrounger

/// Report hides one post; Block hides every post that shares its photos or its title.
@MainActor
final class ModerationTests: XCTestCase {
    private func listing(_ uuid: String, _ title: String, _ images: [String]) -> Listing {
        Listing(id: uuid.hashValue, uuid: uuid, title: title, slug: nil, price: nil, priceString: nil,
                postedDate: .now, location: nil, lat: nil, lon: nil, images: images)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "scrounger.hidden")
        UserDefaults.standard.removeObject(forKey: "scrounger.blocked")
    }

    func testReportHidesOnlyThatPost() {
        let f = Favorites()
        let a = listing("a", "Bike", ["img1"]), b = listing("b", "Bike", ["img1"])
        f.hide(a)
        XCTAssertTrue(f.isHidden(a))
        XCTAssertFalse(f.isHidden(b))
    }

    func testBlockHidesThePostersOtherPosts() {
        let f = Favorites()
        f.block(listing("a", "Free couch!!", ["img1"]))
        XCTAssertTrue(f.isHidden(listing("b", "free couch", ["other"])))   // same title, reposted
        XCTAssertTrue(f.isHidden(listing("c", "Table", ["img1"])))         // same photo
        XCTAssertFalse(f.isHidden(listing("d", "Table", ["img9"])))
        XCTAssertTrue(Favorites().isHidden(listing("b", "free couch", [])))  // survives a relaunch
    }
}
