import SwiftUI

/// Empty / placeholder state. Wraps the system `ContentUnavailableView`, which is already monochrome.
/// Regular-width detail columns use this instead of a blank hole ("Select a transaction").
struct EmptyStateView: View {
    let title: String
    let systemImage: String
    var message: String?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message {
                Text(message)
            }
        }
        .foregroundStyle(AFColor.inkSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AFColor.bgCanvas.ignoresSafeArea())
    }
}
