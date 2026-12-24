import BackgroundTasks
import SwiftUI

@main
struct ScroungerApp: App {
    @StateObject private var favorites = Favorites()
    @Environment(\.scenePhase) private var phase
    static let check = "com.nulljosh.curbside.check"

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(favorites).modifier(TermsGate())
        }
        .onChange(of: phase) { if phase == .background { Self.plan() } }
        .backgroundTask(.appRefresh(Self.check)) { [favorites] in
            await Self.plan()
            await Notices.send(await favorites.check(api: CraigslistAPI()))
        }
    }

    /// Asks iOS for a quiet check in an hour or more. iOS picks the moment.
    @MainActor static func plan() {
        let r = BGAppRefreshTaskRequest(identifier: check)
        r.earliestBeginDate = .now.addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(r)
    }
}

struct RootView: View {
    @StateObject private var model = SearchModel()
    @EnvironmentObject private var favorites: Favorites
    @State private var selection: Listing?
    @State private var showingFilters = false
    @ObservedObject private var asked = Asked.shared
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { browse }
                .tabItem { Label("Browse", systemImage: "magnifyingglass") }.tag(0)
            NavigationStack { saved }
                .tabItem { Label("Saved", systemImage: "star") }.tag(1)
        }
        .task(id: asked.query) {
            guard let q = asked.query else { return }
            asked.query = nil; tab = 0
            model.filters.query = q
            // Its own task: clearing asked.query above cancels this one.
            Task { await model.run() }
        }
        // Asked once there is something to be told about, never on the first launch.
        .onChange(of: favorites.items.count + favorites.searches.count) { old, new in
            if new > old { Task { _ = await Notices.allowed() } }
        }
    }

    private var browse: some View {
        ResultsList(model: model, selection: $selection, savedOnly: nil, usesSelection: false)
            .navigationTitle("Scrounger")
            .navigationDestination(for: Listing.self) { ListingDetailView(listing: $0) }
            .navigationDestination(item: $selection) { ListingDetailView(listing: $0) }
            .searchable(text: $model.filters.query, prompt: "Search listings")
            .onSubmit(of: .search) { Task { await model.run() } }
            // Runs again on every return from a listing, so keep the results already there.
            .task { if model.listings.isEmpty { await model.run() } }
            .toolbar { filterButton }
            .sheet(isPresented: $showingFilters) { filterSheet }
    }

    private var saved: some View {
        ResultsList(model: model, selection: $selection, savedOnly: favorites.items, usesSelection: false)
            .navigationTitle("Saved")
            .navigationDestination(for: Listing.self) { ListingDetailView(listing: $0) }
    }

    private var filterButton: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button { showingFilters = true } label: { Label("Filters", systemImage: "slider.horizontal.3") }
        }
    }

    private var filterSheet: some View {
        NavigationStack {
            FiltersView(filters: $model.filters) {
                showingFilters = false
                Task { await model.run() }
            }
            .navigationTitle("Filters")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { showingFilters = false } }
            }
        }
    }
}
