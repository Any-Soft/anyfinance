import SwiftUI

/// Native toolbar placement keeps this in Duo's control region at both widths.
struct TransactionFilterButton: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Button {
            appState.isTransactionFilterPresented = true
        } label: {
            Label("Filter", systemImage: appState.transactionFilter.isActive
                  ? "line.3.horizontal.decrease.circle.fill" : AFSymbol.filter)
        }
        .accessibilityValue(appState.transactionFilter.isActive ? appState.transactionFilter.title : "All transactions")
    }
}

struct ClearTransactionFiltersButton: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button("Clear filters", systemImage: AFSymbol.close) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                appState.transactionFilter = .all
                appState.selectedSpendingDay = nil
            }
        }
        .accessibilityIdentifier("clear-filters")
    }
}

/// One native toolbar action per preset, immediately beside Filter at either width.
struct SavedFilterShortcutButtons: View {
    @Environment(AppState.self) private var appState
    @Environment(SavedFilterStore.self) private var savedFilters

    var body: some View {
        ForEach(savedFilters.filters) { saved in
            let selected = appState.selectedSavedFilterID == saved.id && appState.transactionFilter == saved.filter
            Menu {
                Text(saved.name)
                Button("Edit filter", systemImage: "slider.horizontal.3") {
                    appState.savedFilterEditorID = saved.id
                    appState.isTransactionFilterPresented = true
                }
            } label: {
                Label(saved.name, systemImage: saved.shortcutSymbol + (selected ? ".fill" : ""))
            } primaryAction: {
                appState.applySavedFilter(saved)
            }
            .accessibilityIdentifier("saved-filter-shortcut-\(saved.id)")
            .accessibilityLabel(selected ? "\(saved.name), active" : saved.name)
            .help(saved.name)
        }
    }
}
