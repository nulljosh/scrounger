import SwiftUI

private let cities = ["vancouver", "victoria", "seattle", "portland", "sfbay", "losangeles", "toronto", "calgary", "montreal", "newyork", "chicago", "boston"]

/// The newest free stuff in your city, on the wrist. Same search as the iPhone app.
struct FreeStuff: View {
    @AppStorage("city") private var city = "vancouver"
    @State private var listings: [Listing] = []
    @State private var failed = false
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List {
                Picker("City", selection: $city) {
                    ForEach(cities, id: \.self) { Text($0 == "sfbay" ? "SF Bay" : $0.capitalized).tag($0) }
                }
                if listings.isEmpty {
                    Text(loading ? "Loading..." : failed ? "Couldn't reach Craigslist. Pull down to try again." : "Nothing free right now.")
                        .foregroundStyle(.secondary)
                }
                ForEach(listings) { listing in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(listing.title).font(.headline).lineLimit(3)
                        HStack {
                            Text(listing.postedDate.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
                            if let place = listing.location, !place.isEmpty { Text("· \(place)").lineLimit(1) }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Free stuff")
            .refreshable { await load() }
            .task(id: city) { await load() }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        var filters = SearchFilters()
        filters.category = "zip"
        filters.city = city
        filters.sort = "date"
        do {
            listings = Array(try await CraigslistAPI().search(filters).listings.prefix(40))
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
