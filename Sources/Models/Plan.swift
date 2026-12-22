import Foundation
import UserNotifications

/// How far you are with something you want to buy. Kept on this device only.
struct Plan: Codable, Hashable {
    enum Step: String, Codable, CaseIterable, Identifiable {
        case watching, messaged, agreed, bought
        var id: String { rawValue }
        var words: String {
            switch self {
            case .watching: "Watching"
            case .messaged: "Messaged"
            case .agreed: "Agreed"
            case .bought: "Bought"
            }
        }
    }
    var step = Step.watching
    var offer = ""
    var note = ""
    var pickup: Date?

    /// What the offer saves against the asking price, once both are known.
    func saves(on price: Int?) -> Int? {
        guard let price, let offer = Int(offer.filter(\.isNumber)), offer < price else { return nil }
        return price - offer
    }

    /// An hour before the pickup, or nothing if that has passed or the deal is done.
    func reminder(now: Date = .now) -> Date? {
        guard step != .bought, let at = pickup?.addingTimeInterval(-3600), at > now else { return nil }
        return at
    }
}

/// What a quiet check found that is worth a notification.
struct Alert: Hashable {
    let id: String, title: String, body: String

    static func make(before: [Listing], after: [Listing], searches old: [SavedSearch], now new: [SavedSearch]) -> [Alert] {
        let was = Dictionary(before.map { ($0.id, $0) }) { a, _ in a }
        let drops = after.compactMap { l -> Alert? in
            guard let b = was[l.id] else { return nil }
            if let p = l.price, let q = b.price, p < q { return Alert(id: "drop-\(l.uuid)-\(p)", title: "Price drop: now $\(p), was $\(q)", body: l.title) }
            if l.gone == true, b.gone != true { return Alert(id: "gone-\(l.uuid)", title: "No longer for sale", body: l.title) }
            return nil
        }
        let counts = Dictionary(old.map { ($0.id, $0.fresh) }) { a, _ in a }
        let fresh = new.compactMap { s -> Alert? in
            guard s.fresh > (counts[s.id] ?? 0) else { return nil }
            return Alert(id: "new-\(s.filters.label)", title: s.fresh == 1 ? "1 new post" : "\(s.fresh) new posts", body: s.filters.label)
        }
        return drops + fresh
    }
}

enum Notices {
    static func allowed() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func send(_ alerts: [Alert]) async {
        for a in alerts {
            let c = UNMutableNotificationContent()
            c.title = a.title; c.body = a.body; c.sound = .default
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.id, content: c, trigger: nil))
        }
    }

    /// One reminder per listing: setting it again moves it, clearing the date removes it.
    static func remind(_ plan: Plan, of listing: Listing) async {
        let id = "pickup-\(listing.uuid)", center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let at = plan.reminder(), await allowed() else { return }
        let c = UNMutableNotificationContent()
        c.title = "Pickup in an hour"
        c.body = [listing.title, listing.location].compactMap { $0 }.joined(separator: ", ")
        c.sound = .default
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        try? await center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }
}
