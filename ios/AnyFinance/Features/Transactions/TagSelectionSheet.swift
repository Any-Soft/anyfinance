import SwiftUI

/// Concise, flat tag choices. Done applies the full set and retains merchant learning.
struct TagSelectionSheet: View {
    let categories: [Category]
    let emptyChoice: TagPillModel
    let onApply: ([CategoryID]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var picker: TagPickerModel

    init(selection: [CategoryID], categories: [Category], emptyChoice: TagPillModel = .uncategorized,
         onApply: @escaping ([CategoryID]) -> Void) {
        self.categories = categories
        self.emptyChoice = emptyChoice
        self.onApply = onApply
        _picker = State(initialValue: TagPickerModel(selection: selection, categories: categories))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                FlowLayout(spacing: AFSpace.s4) {
                    choice(emptyChoice, selected: picker.selection.isEmpty, identifier: "pick-no-tags") { picker.clear() }
                    ForEach(picker.rows(categories: categories)) { tag in
                        choice(tag.pill, selected: tag.isSelected, identifier: "pick-tag-\(tag.id.rawValue)") {
                            picker.toggle(tag.tagID)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, AFSpace.s12)
                .padding(.vertical, AFSpace.s4)
            }
            .background(AFColor.bgCanvas)
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: AFSymbol.close) { dismiss() }
                        .accessibilityIdentifier("close-tag-picker")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: AFSymbol.confirm) {
                        onApply(picker.selection)
                        dismiss()
                    }
                    .accessibilityIdentifier("apply-tags")
                }
            }
        }
        .afSheetHorizontalBars()
        .presentationDetents([.large])
        .presentationBackground(AFColor.bgCanvas)
        .presentationDragIndicator(.visible)
    }

    private func choice(_ pill: TagPillModel, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TagPill(pill)
                .overlay {
                    Capsule().strokeBorder(selected ? AFColor.inkPrimary : .clear, lineWidth: 1.5)
                }
                .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? AFSpace.rowMinHeight : AFSpace.tagPickerRowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pill.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
