import SwiftUI

/// Create or edit one tag: name, emoji, color (the only color in the UI is a tag's own) and group. Editing also offers
/// Delete, which confirms first and then removes the tag from every transaction. The rules live in `TagDraft` and
/// `TagsViewModel`.
struct TagEditorSheet: View {
    let target: TagEditorTarget

    @Environment(TagsViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TagDraft()
    @State private var didLoad = false
    @State private var isConfirmingDelete = false

    private var isEditing: Bool {
        if case .edit = target { true } else { false }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Spacer(minLength: 0)
                        TagPill(TagPillModel(
                            emoji: draft.normalizedEmoji,
                            name: draft.trimmedName.isEmpty ? "Tag" : draft.trimmedName,
                            color: draft.color
                        ))
                        Spacer(minLength: 0)
                    }
                    .afListContentRow()
                }

                Section {
                    TextField("Tag name", text: $draft.name)
                        .font(AFFont.body)
                        .textInputAutocapitalization(.words)
                        .afListRow()
                    LabeledContent("Emoji") {
                        TextField("🏷️", text: $draft.emoji)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80)
                            .onChange(of: draft.emoji) { _, value in
                                // One emoji: keep the last character typed.
                                if value.count > 1 { draft.emoji = String(value.suffix(1)) }
                            }
                    }
                    .font(AFFont.body)
                    .afListRow()
                } header: {
                    SectionHeader("Name")
                }

                Section {
                    Toggle("Include in totals", isOn: $draft.includesInSpending)
                        .tint(AFColor.controlOn)
                        .accessibilityIdentifier("tag-include-in-spending")
                        .afListRow()
                } footer: {
                    Text("Turn off to exclude transactions with this tag from Net, Spending and Income for every month, even if they also have other tags.")
                }

                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AFSpace.s12), count: 4), spacing: AFSpace.s12) {
                        ForEach(TagColor.allCases) { color in
                            Button {
                                draft.color = color
                            } label: {
                                Circle()
                                    .fill(color.ink)
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if draft.color == color {
                                            Image(systemName: AFSymbol.confirm)
                                                .font(.caption.bold())
                                                .foregroundStyle(AFColor.inkInverse)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.displayName)
                            .accessibilityAddTraits(draft.color == color ? .isSelected : [])
                        }
                    }
                    .afListContentRow()
                } header: {
                    SectionHeader("Color")
                }

                Section {
                    Picker(selection: $draft.groupID) {
                        Text("None").tag(TagGroupID?.none)
                        ForEach(viewModel.groupChoices) { group in
                            Text(group.name).tag(Optional(group.id))
                        }
                    } label: {
                        Label("Group", systemImage: AFSymbol.group)
                    }
                    .font(AFFont.body)
                    .afListRow()
                } header: {
                    SectionHeader("Group")
                } footer: {
                    Text("A tag can be in one group, or none.")
                }

                if isEditing {
                    Section {
                        Button(role: .destructive) {
                            isConfirmingDelete = true
                        } label: {
                            Label("Delete tag", systemImage: AFSymbol.delete)
                        }
                        .afListRow()
                    }
                }
            }
            .afGroupedList()
            .navigationTitle(isEditing ? "Edit tag" : "New tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", systemImage: AFSymbol.close)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if viewModel.save(draft, as: target) { dismiss() }
                    } label: {
                        Label("Save", systemImage: AFSymbol.confirm)
                    }
                    .disabled(!draft.isValid)
                }
            }
            .confirmationDialog("Delete tag?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete tag", role: .destructive) {
                    if case .edit(let id) = target {
                        viewModel.deleteTag(id)
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if case .edit(let id) = target { Text(viewModel.deleteConfirmation(for: id)) }
            }
        }
        .afSheetHorizontalBars()
        .onAppear {
            guard !didLoad else { return }
            draft = viewModel.draft(for: target)
            didLoad = true
        }
    }
}

/// Reorder and delete tag groups. Edit mode is always on, so the drag handles and delete controls are visible on both
/// compact and regular widths. Deleting a group keeps its tags (they become ungrouped).
struct ManageGroupsSheet: View {
    @Environment(TagsViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var renaming: TagGroupID?
    @State private var isAdding = false
    @State private var pendingDelete: TagGroupID?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(viewModel.groupChoices) { group in
                        Button {
                            renaming = group.id
                        } label: {
                            Label(group.name, systemImage: AFSymbol.group)
                                .font(AFFont.body)
                                .foregroundStyle(AFColor.inkPrimary)
                        }
                        .frame(minHeight: groupRowHeight)
                        .afTransactionRow()
                    }
                    .onMove { viewModel.moveGroups(from: $0, to: $1) }
                    .onDelete { offsets in
                        pendingDelete = offsets.first.map { viewModel.groupChoices[$0].id }
                    }
                } footer: {
                    Text("Drag to reorder. Tap a group to rename it. Deleting a group keeps its tags.")
                }
                Section {
                    Button {
                        isAdding = true
                    } label: {
                        Label("New group", systemImage: AFSymbol.newGroup)
                    }
                    .frame(minHeight: groupRowHeight)
                    .afTransactionRow()
                }
            }
            .afTransactionList()
            .listSectionSpacing(AFSpace.s8)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit groups")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Done", systemImage: AFSymbol.confirm)
                    }
                }
            }
            .groupNameAlert(
                title: "Rename group", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
                initialName: renaming.map(viewModel.groupName) ?? ""
            ) { name in
                if let id = renaming { viewModel.saveGroup(name: name, as: .rename(id)) }
            }
            .groupNameAlert(title: "New group", isPresented: $isAdding, initialName: "") { name in
                viewModel.saveGroup(name: name, as: .new)
            }
            .confirmationDialog(
                "Delete group?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible, presenting: pendingDelete
            ) { id in
                Button("Delete group", role: .destructive) { viewModel.deleteGroup(id) }
                Button("Cancel", role: .cancel) {}
            } message: { id in
                Text("Delete \(viewModel.groupName(id))? Its tags are kept and become ungrouped.")
            }
        }
        .afSheetHorizontalBars()
    }

    private var groupRowHeight: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? AFSpace.rowMinHeight : AFSpace.tagListRowHeight
    }
}

/// A one-field alert for naming a group (new or rename). The field starts at `initialName` each time it appears.
private struct GroupNameAlert: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let initialName: String
    let onSave: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: $isPresented) {
                TextField("Group name", text: $name)
                Button("Save") { onSave(name) }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: isPresented) { _, shown in
                if shown { name = initialName }
            }
    }
}

extension View {
    func groupNameAlert(
        title: String, isPresented: Binding<Bool>, initialName: String, onSave: @escaping (String) -> Void
    ) -> some View {
        modifier(GroupNameAlert(title: title, isPresented: isPresented, initialName: initialName, onSave: onSave))
    }
}

#Preview("Tag editor") {
    let store = PreviewData.store()
    let appState = AppState()
    TagEditorSheet(target: .new(groupID: nil))
        .featureModels(FeatureModels(store: store, appState: appState))
}
