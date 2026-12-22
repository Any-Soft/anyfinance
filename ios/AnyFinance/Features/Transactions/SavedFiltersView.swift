import SwiftUI

struct SavedFiltersView: View {
    @Environment(SavedFilterStore.self) private var savedFilters
    @Environment(\.dismiss) private var dismiss
    let onSelect: (SavedTransactionFilter) -> Void

    var body: some View {
        List {
            SettingsSection {
                ForEach(savedFilters.filters) { saved in
                    SavedFilterRow(saved: saved) {
                        onSelect(saved)
                        dismiss()
                    }
                    .afSettingsRow()
                }
                if let error = savedFilters.loadError {
                    Text(error).foregroundStyle(AFColor.inkSecondary).afSettingsRow()
                } else if savedFilters.filters.isEmpty {
                    Text("Save a filter to add its shortcut beside Filter.")
                        .foregroundStyle(AFColor.inkSecondary).afSettingsRow()
                }
            }
        }
        .afSettingsList()
        .accessibilityIdentifier("saved-filter-list")
        .navigationTitle("Saved filters")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SavedFilterRow: View {
    let saved: SavedTransactionFilter
    let onSelect: () -> Void
    @Environment(SavedFilterStore.self) private var savedFilters
    @Environment(AppState.self) private var appState
    @State private var isRenaming = false
    @State private var name = ""
    @State private var errorMessage: String?

    private var isSelected: Bool {
        appState.selectedSavedFilterID == saved.id && appState.transactionFilter == saved.filter
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: AFSpace.s8) {
                Image(systemName: isSelected ? "bookmark.fill" : "bookmark")
                Text(saved.name).font(AFFont.body).lineLimit(2)
                Spacer(minLength: 0)
            }
            .foregroundStyle(AFColor.inkPrimary)
            .frame(minHeight: AFSpace.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("saved-filter-\(saved.id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button("Rename", systemImage: "pencil") { name = saved.name; isRenaming = true }
            Button("Delete saved filter", systemImage: AFSymbol.delete, role: .destructive) {
                do {
                    try savedFilters.delete(saved.id)
                    if appState.selectedSavedFilterID == saved.id { appState.selectedSavedFilterID = nil }
                } catch { errorMessage = error.localizedDescription }
            }
        }
        .alert("Rename filter", isPresented: $isRenaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { }
            Button("Save") {
                do { try savedFilters.rename(saved.id, to: name) }
                catch { errorMessage = error.localizedDescription }
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("Couldn’t update filter", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
        } message: { Text(errorMessage ?? "Please try again.") }
    }
}
