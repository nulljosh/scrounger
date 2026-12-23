import SwiftUI

@MainActor struct FiltersView: View {
    @Binding var filters: SearchFilters
    var onSearch: () -> Void

    @State private var cityQuery = ""
    @State private var cities: [City] = []
    @State private var nearMe = NearMe()
    @State private var locating = false
    @State private var locateError: String?

    /// The matches, always including the selected city so the picker never shows an empty selection.
    private var options: [City] {
        let m = City.matching(cityQuery, in: cities)
        return m.contains { $0.slug == filters.city } ? m : [City(slug: filters.city, name: filters.city)] + m
    }

    var body: some View {
        Form {
            #if os(macOS)
            // iOS gets this from .searchable on the results list.
            Section { TextField("Search", text: $filters.query, prompt: Text("Search listings")) }
            #endif
            Section("Where") {
                Button(locating ? "Finding you…" : "Near me") { findMe() }
                    .disabled(locating)
                if let locateError { Text(locateError).font(.footnote).foregroundStyle(.secondary) }
                TextField("Find", text: $cityQuery, prompt: Text("Filter cities"))
                Picker("City", selection: $filters.city) {
                    ForEach(options) { city in
                        Text(city.name).tag(city.slug)
                    }
                }
                field("Postal", text: $filters.postal, prompt: "Postal or ZIP")
                field("Radius", text: $filters.distance, prompt: "km", number: true)
            }
            Section("What") {
                Picker("Category", selection: $filters.category) {
                    ForEach(Category.all) { Text($0.name).tag($0.id) }
                }
                field("Min price", text: $filters.minPrice, prompt: "$0", number: true)
                field("Max price", text: $filters.maxPrice, prompt: "Any", number: true)
                Toggle("Has photo", isOn: $filters.hasPhoto)
                Picker("Sort", selection: $filters.sort) {
                    ForEach(SearchFilters.sorts, id: \.0) { Text($0.1).tag($0.0) }
                }
            }
            Section {
                Button(action: onSearch) { Text("Search").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }
        }
        .formStyle(.grouped)
        .onSubmit(onSearch)
        .task { cities = await City.load() }
    }

    /// The Mac form draws a field's name beside it. iPhone shows only the prompt, so the name is added there.
    @ViewBuilder private func field(_ name: String, text: Binding<String>, prompt: String, number: Bool = false) -> some View {
        #if os(iOS)
        LabeledContent(name) {
            TextField(name, text: text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .keyboardType(number ? .numberPad : .default)
        }
        #else
        TextField(name, text: text, prompt: Text(prompt))
        #endif
    }

    /// Nearest city to the device, ranked by deal, then search.
    private func findMe() {
        locating = true
        locateError = nil
        Task {
            defer { locating = false }
            do {
                let loc = try await nearMe.locate()
                guard let slug = await AreaDirectory.shared.nearest(lat: loc.coordinate.latitude,
                                                                    lon: loc.coordinate.longitude) else {
                    locateError = "Couldn't load the city list."
                    return
                }
                filters.city = slug
                filters.sort = "deal"
                onSearch()
            } catch {
                locateError = error.localizedDescription
            }
        }
    }
}
