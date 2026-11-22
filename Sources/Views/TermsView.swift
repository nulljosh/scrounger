import SwiftUI

/// Shown once, before the first search (App Review 1.2): the rules for listings other people post.
struct TermsGate: ViewModifier {
    @AppStorage("scrounger.terms.v1") private var agreed = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { !agreed }, set: { _ in })) {
            TermsView { agreed = true }.interactiveDismissDisabled()
        }
    }
}

struct TermsView: View {
    var agree: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Before you browse").font(.largeTitle.bold())
                Text("Scrounger shows listings that other people post on Craigslist. To use it, you agree to these terms and to Apple's standard licence agreement.")
                Text("There is no tolerance for objectionable content or abusive users.").fontWeight(.semibold)
                Text("Report any listing that is a scam, offensive, abusive or illegal: open it and choose Report listing from the More menu. It leaves your results at once, and the developer reads every report within 24 hours.")
                Text("Block a poster from the same menu to remove their listings from your results right away. The developer is told about every block.")
                Link("Apple's standard licence agreement",
                     destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Button(action: agree) { Text("Agree").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
        }
        .frame(minWidth: 360, minHeight: 420)
    }
}
