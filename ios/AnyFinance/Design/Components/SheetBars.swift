import SwiftUI

extension View {
    /// Sheets keep horizontal top and bottom bars on iPhone Duo.
    ///
    /// On the outer display (and the inner display in landscape) iOS presents a sheet's toolbar as a vertical side
    /// bar by default. Our sheets are short task surfaces (Close or Cancel leading, actions trailing, optional
    /// bottom-bar actions), and a side bar there floats over the sheet's own content. Apply this to the sheet's
    /// `NavigationStack`: it opts only that navigation container out, so the app underneath keeps its native
    /// vertical side bars (docs/iphone-duo-notes.md §5).
    func afSheetHorizontalBars() -> some View {
        toolbarVerticalBehavior(.disabled)
    }
}
