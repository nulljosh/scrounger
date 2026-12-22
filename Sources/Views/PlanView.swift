import MapKit
import SwiftUI

/// Your side of a deal: where it stands, your offer, a note, and when you pick it up.
struct PlanView: View {
    let listing: Listing
    @EnvironmentObject private var favorites: Favorites

    private var plan: Binding<Plan> {
        Binding { favorites.plans[listing.uuid] ?? Plan() } set: { favorites.set($0, for: listing) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your plan").font(.headline)
            Picker("Step", selection: plan.step) { ForEach(Plan.Step.allCases) { Text($0.words).tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
            HStack {
                TextField("Your offer", text: plan.offer)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 140)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                if let saves = plan.wrappedValue.saves(on: listing.price) {
                    Text("$\(saves) under asking").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            TextField("Notes: what to check, what the seller said", text: plan.note, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...6)
            Toggle("Pickup", isOn: Binding { plan.wrappedValue.pickup != nil } set: { on in
                plan.wrappedValue.pickup = on ? Calendar.current.date(byAdding: .day, value: 1, to: .now) : nil
            })
            if plan.wrappedValue.pickup != nil {
                DatePicker("When", selection: Binding { plan.wrappedValue.pickup ?? .now } set: { plan.wrappedValue.pickup = $0 }, in: Date.now...)
                Text("You get a reminder an hour before.").font(.footnote).foregroundStyle(.secondary)
            }
            if let lat = listing.lat, let lon = listing.lon {
                Button("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") {
                    let place = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
                    place.name = listing.title
                    place.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onDisappear { let p = plan.wrappedValue, l = listing; Task { await Notices.remind(p, of: l) } }
    }
}
