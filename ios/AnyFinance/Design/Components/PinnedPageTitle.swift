import SwiftUI

/// Vertical bars leave room for a compact heading in the content, independent of the
/// system's larger native title inset. Horizontal bars retain their standard title.
private struct PinnedPageTitle: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    let title: String

    func body(content: Content) -> some View {
        let pinsTitle = sizeClass == .regular && verticalEdge != nil
        // One structure for both bar orientations: `content` keeps its identity (and with it the pager, scroll
        // positions and measurements) when a rotation moves the bars.
        VStack(spacing: 0) {
            if pinsTitle {
                Text(title)
                    .font(AFFont.headline)
                    .foregroundStyle(AFColor.inkPrimary)
                    // Match the sidebar brand's top inset while retaining the compact header height.
                    .padding(.top, AFSpace.s16)
                    .frame(maxWidth: .infinity, minHeight: AFSpace.rowMinHeight, alignment: .topLeading)
                    .padding(.horizontal, AFSpace.s16)
                    .background(AFColor.bgCanvas)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("content-page-title")
            }
            content
        }
        .ignoresSafeArea(.container, edges: pinsTitle ? .top : [])
        .navigationTitle(pinsTitle ? "" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarMinimizationBehavior(.never, for: .navigationBar)
    }
}

extension View {
    func afPinnedPageTitle(_ title: String) -> some View {
        modifier(PinnedPageTitle(title: title))
    }
}
