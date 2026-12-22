import SwiftUI

/// Keep transaction aggregation outside the view that updates for every scrub position.
struct MonthlySpendingCard: View {
    @Environment(DashboardViewModel.self) private var viewModel

    var body: some View {
        @Bindable var viewModel = viewModel
        MonthlySpendingContent(model: viewModel.monthlySpending, selectedDay: $viewModel.selectedSpendingDay)
    }
}
