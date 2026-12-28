import SwiftUI

struct ListingDetailView: View {
    let listing: Listing
    var api = CraigslistAPI()
    @EnvironmentObject private var favorites: Favorites
    @Environment(\.dismiss) private var dismiss
    @State private var reporting = false
    @State private var blocking = false

    @State private var detail: PostingDetail?
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                gallery
                header
                if let detail, !detail.attributes.isEmpty { attributes(detail) }
                if favorites.contains(listing) { PlanView(listing: listing) } else {
                    Button("Plan this buy", systemImage: "checklist") { favorites.set(Plan(), for: listing) }.buttonStyle(.borderedProminent)
                }
                bodyText
                if let link = detail?.url ?? listing.url {
                    Link("View original posting", destination: link)
                        .font(.body.weight(.semibold))
                }
            }
            .padding()
            .frame(maxWidth: 700, alignment: .leading)
        }
        .navigationTitle(listing.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem {
                let saved = favorites.contains(listing)
                Button { favorites.toggle(listing) } label: {
                    Label(saved ? "Remove from saved" : "Save listing", systemImage: saved ? "star.fill" : "star")
                }
            }
            ToolbarItem {
                if let link = detail?.url ?? listing.url {
                    ShareLink(item: link, subject: Text(listing.title))
                }
            }
            ToolbarItem {
                Menu {
                    Button("Report listing", systemImage: "flag") { reporting = true }
                    Button("Block poster", systemImage: "hand.raised", role: .destructive) { blocking = true }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
        .confirmationDialog("Report this listing?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(["Scam or fraud", "Offensive or abusive", "Prohibited item", "Something else"], id: \.self) { reason in
                Button(reason) { moderate("report", reason) }
            }
        } message: {
            Text("It leaves your results now, and the developer reads every report within 24 hours.")
        }
        .confirmationDialog("Block this poster?", isPresented: $blocking, titleVisibility: .visible) {
            Button("Block poster", role: .destructive) { moderate("block", "") }
        } message: {
            Text("Their listings leave your results right away, and the developer is told.")
        }
        .task {
            favorites.viewed(listing)
            await load()
        }
    }

    private var gallery: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array((detail?.images ?? listing.imageURLs).enumerated()), id: \.offset) { n, url in
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fit)
                    } placeholder: {
                        Rectangle().fill(.quaternary).frame(width: 220)
                    }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel("Photo \(n + 1)")
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(listing.priceString ?? "No price").font(.title2.weight(.bold))
            Text(listing.title).font(.headline)
            if let place = detail?.location ?? listing.location {
                Text(place).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func attributes(_ detail: PostingDetail) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(detail.attributes.enumerated()), id: \.offset) { _, attr in
                Text("\(attr.label): \(attr.value)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // Text(), never an HTML renderer: the body is written by strangers and has
    // already been stripped to plain text by CraigslistAPI.sanitize.
    @ViewBuilder private var bodyText: some View {
        if let failure {
            Text(failure).foregroundStyle(.secondary)
        } else if let detail {
            Text(detail.body).textSelection(.enabled)
        } else {
            ProgressView("Loading the posting")
        }
    }

    private func moderate(_ kind: String, _ reason: String) {
        if kind == "block" { favorites.block(listing) } else { favorites.hide(listing) }
        let api = api, listing = listing
        Task { await api.report(listing, kind: kind, reason: reason) }
        #if os(iOS)
        dismiss() // On the Mac this would close the window; its detail column clears itself.
        #endif
    }

    private func load() async {
        do { detail = try await api.detail(uuid: listing.uuid) }
        catch { failure = "Couldn't load this posting. Open the original instead." }
    }
}
