import SwiftUI

/// Both shells present the same route stack, so Back and folding preserve the opening screen.
struct DetailDestinationView: View {
    let route: DetailRoute

    var body: some View {
        switch route {
        case .account(let id): AccountDetailView(id: id)
        case .tag(let id): TagDetailView(id: id)
        case .untaggedTransactions: UntaggedTransactionsView()
        }
    }
}
