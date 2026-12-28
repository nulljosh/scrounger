import MapKit
import SwiftUI

/// The results column. Both shells wrap this; only the chrome around it differs.
struct ResultsList: View {
    @ObservedObject var model: SearchModel
    @Binding var selection: Listing?
    var savedOnly: [Listing]?
    /// The macOS shell drives its detail column from the selection. In iPhone's plain
    /// NavigationStack a List selection binding swallows the tap, so rows never navigate.
    var usesSelection = true
    @EnvironmentObject private var favorites: Favorites
    @State private var showMap = false

    /// Reported and blocked posts leave every list, the map and the recent strip at once.
    private var listings: [Listing] { (savedOnly ?? model.listings).filter { !favorites.isHidden($0) } }
    private var recent: [Listing] { favorites.recent.filter { !favorites.isHidden($0) } }

    var body: some View {
        Group {
            if showMap && savedOnly == nil {
                mapView
            } else if usesSelection {
                List(selection: $selection) { rows }
            } else {
                List { rows }
            }
        }
        .overlay { statusOverlay }
        .safeAreaInset(edge: .top) {
            if savedOnly == nil {
                VStack(spacing: 0) {
                    categoryChips
                    if !favorites.searches.isEmpty { savedSearchChips }
                }
                .background(.bar)
            }
        }
        .toolbar {
            if savedOnly == nil {
                ToolbarItem {
                    Toggle(isOn: $showMap) { Label("Map", systemImage: "map") }.toggleStyle(.button)
                }
                ToolbarItem {
                    let saved = favorites.isSaved(model.filters)
                    Button {
                        favorites.toggleSearch(model.filters, newest: newest)
                    } label: {
                        Label(saved ? "Forget search" : "Save search", systemImage: saved ? "bookmark.fill" : "bookmark")
                    }
                    .disabled(model.listings.isEmpty)
                }
            }
        }
        .task(id: savedOnly == nil) {
            let api = CraigslistAPI()
            if savedOnly == nil { await favorites.countNew(api: api) } else { await favorites.recheck(api: api) }
        }
        .onChange(of: model.listings) { favorites.seen(model.filters, newest: newest) }
    }

    private var newest: Date { model.listings.map(\.postedDate).max() ?? .distantPast }

    private var savedSearchChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(favorites.searches) { s in
                    let title = s.fresh > 0 ? "\(s.filters.label) · \(s.fresh > 99 ? "99+" : "\(s.fresh)") new" : s.filters.label
                    if s.filters == model.filters {
                        Button(title) {}.buttonStyle(.borderedProminent).accessibilityAddTraits(.isSelected)
                    } else {
                        Button(title) {
                            model.filters = s.filters
                            Task { await model.run() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .buttonBorderShape(.capsule)
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    private var pins: [(listing: Listing, at: CLLocationCoordinate2D)] {
        listings.compactMap { l in
            guard let lat = l.lat, let lon = l.lon else { return nil }
            return (l, CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
    }

    /// Selecting a pin opens the listing the same way a row does (detail column on Mac, push on iPhone).
    private var mapView: some View {
        Map {
            ForEach(pins, id: \.listing.id) { pin in
                Annotation(pin.listing.priceString ?? "", coordinate: pin.at) {
                    Button { selection = pin.listing } label: {
                        Circle().fill(.tint).frame(width: 18, height: 18)
                            .overlay(Circle().stroke(.white, lineWidth: 3))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pin.listing.title)
                }
            }
        }
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Category.all) { cat in
                    if model.filters.category == cat.id {
                        Button(cat.name) {}.buttonStyle(.borderedProminent).accessibilityAddTraits(.isSelected)
                    } else {
                        Button(cat.name) {
                            model.filters.category = cat.id
                            Task { await model.run() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .buttonBorderShape(.capsule)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder private var rows: some View {
        if savedOnly == nil, !recent.isEmpty {
            Section("Recently viewed") { recentStrip }
        }
        ForEach(listings) { row($0) }
    }

    /// Buttons, not NavigationLinks: a link nested in a List row takes over the whole row.
    private var recentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(recent) { listing in
                    Button { selection = listing } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            AsyncImage(url: listing.thumbURL) { $0.resizable().aspectRatio(contentMode: .fill) }
                                placeholder: { Rectangle().fill(.quaternary) }
                                .frame(width: 112, height: 84)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Text(listing.priceString ?? "No price").font(.subheadline.weight(.semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(listing.title), \(listing.priceString ?? "no price")")
                }
            }
        }
    }

    private func row(_ listing: Listing) -> some View {
        NavigationLink(value: listing) { ListingRow(listing: listing) }
    }

    @ViewBuilder private var statusOverlay: some View {
        if savedOnly != nil {
            // Saved listings are already on the device, so a search running elsewhere never covers them.
            if listings.isEmpty {
                ContentUnavailableView("Nothing saved yet", systemImage: "star",
                                       description: Text("Tap the star on a listing to keep it here."))
            }
        } else if model.isLoading {
            // First search: grey rows the shape of real ones, so the list never sits blank.
            // A refine keeps the old rows under a spinner.
            if listings.isEmpty { PlaceholderRows() } else {
                Label { Text(model.filters.sort == "deal" ? "Finding the best deals" : "Searching") } icon: { ProgressView().controlSize(.small) }
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 16).frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
        } else if listings.isEmpty {
            if model.failed {
                ContentUnavailableView {
                    Label(model.message ?? "Couldn't load listings.", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try again") { Task { await model.run() } }
                }
            } else {
                ContentUnavailableView(model.message ?? "Search to begin.",
                                       systemImage: "magnifyingglass")
            }
        }
    }
}

/// Grey stand-ins with ListingRow's geometry (84pt thumbnail, price, title, place), shown while
/// the first search runs. Hidden from VoiceOver: the loading state is announced by the list itself.
struct PlaceholderRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<8, id: \.self) { _ in
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary)
                        .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(.quaternary).frame(width: 72, height: 16)
                        Capsule().fill(.quaternary).frame(maxWidth: 220).frame(height: 12)
                        Capsule().fill(.quaternary).frame(width: 120, height: 10)
                    }
                    .padding(.top, 4)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 20)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.background)
        .accessibilityHidden(true)
    }
}
