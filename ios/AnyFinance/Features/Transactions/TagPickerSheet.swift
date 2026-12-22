import SwiftUI

/// Transaction editing uses the same expanded multi-select sheet as rule editing.
struct TagPickerSheet: View {
    let id: TransactionID
    let picker: TagPickerModel
    @Environment(TransactionsViewModel.self) private var viewModel
    @Environment(FinanceStore.self) private var store

    var body: some View {
        TagSelectionSheet(selection: picker.selection, categories: store.categories) {
            viewModel.setTags($0, for: id)
        }
    }
}
