import SwiftUI

struct TransactionFilterSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(FinanceStore.self) private var store
    @Environment(SavedFilterStore.self) private var savedFilters
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TransactionFilterDraft
    @State private var editingID: UUID?
    @State private var isNamingFilter = false
    @State private var saveAsNew = false
    @State private var filterName = ""
    @State private var errorMessage: String?

    init(filter: TransactionFilter, savedFilter: SavedTransactionFilter? = nil, calendar: Calendar) {
        _draft = State(initialValue: TransactionFilterDraft(savedFilter?.filter ?? filter, calendar: calendar))
        _editingID = State(initialValue: savedFilter?.id)
    }

    private var matchingCount: Int {
        guard let filter = draft.filter else { return 0 }
        let categories = store.categoryLookup
        return store.transactions.filter { filter.matches($0, categories: categories, calendar: draft.calendar) }.count
    }

    var body: some View {
        NavigationStack {
            List {
                SettingsSection {
                    NavigationLink {
                        SavedFiltersView { saved in
                            draft = TransactionFilterDraft(saved.filter, calendar: draft.calendar, locale: draft.locale)
                            editingID = saved.id
                        }
                    } label: {
                        LabeledContent("Saved filters", value: "\(savedFilters.filters.count)")
                    }
                    .accessibilityIdentifier("saved-filters")
                    .afSettingsRow()
                    Button {
                        saveAsNew = false
                        filterName = savedFilters.filter(id: editingID)?.name ?? ""
                        isNamingFilter = true
                    } label: {
                        Label(editingID == nil ? "Save filter" : "Update saved filter", systemImage: "bookmark")
                    }
                    .disabled(draft.filter?.isActive != true || savedFilters.loadError != nil)
                    .accessibilityIdentifier("save-filter")
                    .afSettingsRow()
                    if editingID != nil {
                        Button("Save as new filter", systemImage: "bookmark.badge.plus") {
                            saveAsNew = true
                            filterName = ""
                            isNamingFilter = true
                        }
                        .disabled(draft.filter?.isActive != true)
                        .afSettingsRow()
                    }
                }
                SettingsSection {
                    TextField("Merchant or bank description", text: $draft.selection.name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("filter-name")
                        .afSettingsRow()
                } header: { SectionHeader("Name") }

                SettingsSection {
                    HStack(spacing: AFSpace.s16) {
                        amountField("Minimum", text: $draft.minimumText, id: "filter-minimum")
                        amountField("Maximum", text: $draft.maximumText, id: "filter-maximum")
                    }
                    .afSettingsRow()
                } header: { SectionHeader("Amount") } footer: {
                    Text("Use positive amounts for money in or out. Amounts use each transaction’s currency.")
                }

                SettingsSection {
                    Picker("Status", selection: $draft.selection.status) {
                        ForEach(TransactionFilter.Status.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("filter-status")
                    .afSettingsRow()
                    Picker("Type", selection: $draft.selection.kind) {
                        Text("All").tag(TransactionKind?.none)
                        ForEach(TransactionKind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                    .accessibilityIdentifier("filter-kind")
                    .afSettingsRow()
                }

                SettingsSection {
                    DisclosureGroup {
                        FilterChoice("No tags", isSelected: $draft.selection.includesUntagged)
                        ForEach(store.categories.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { tag in
                            FilterChoice("\(tag.emoji) \(tag.name)", isSelected: selected(tag.id, in: $draft.selection.tagIDs))
                                .accessibilityIdentifier("filter-tag-\(tag.id.rawValue)")
                        }
                    } label: {
                        selectionLabel("Tags", count: draft.selection.tagIDs.count + (draft.selection.includesUntagged ? 1 : 0))
                    }
                    .afSettingsContentRow()
                    DisclosureGroup {
                        FilterChoice("Ungrouped tags", isSelected: $draft.selection.includesUngrouped)
                        ForEach(store.groups.sorted { $0.sortOrder < $1.sortOrder }) { group in
                            FilterChoice(group.name, isSelected: selected(group.id, in: $draft.selection.groupIDs))
                                .accessibilityIdentifier("filter-group-\(group.id.rawValue)")
                        }
                    } label: {
                        selectionLabel("Groups", count: draft.selection.groupIDs.count + (draft.selection.includesUngrouped ? 1 : 0))
                    }
                    .afSettingsContentRow()
                    DisclosureGroup {
                        ForEach(store.accounts.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { account in
                            FilterChoice(account.name, isSelected: selected(account.id, in: $draft.selection.accountIDs))
                                .accessibilityIdentifier("filter-account-\(account.id.rawValue)")
                        }
                    } label: {
                        selectionLabel("Accounts", count: draft.selection.accountIDs.count)
                    }
                    .afSettingsContentRow()
                } footer: {
                    Text("Matches any selection within a field, and all selected fields together.")
                }

                SettingsSection {
                    DisclosureGroup {
                        Toggle("Start date", isOn: dateEnabled($draft.selection.startDate))
                        if draft.selection.startDate != nil {
                            DatePicker("From", selection: dateValue($draft.selection.startDate), displayedComponents: .date)
                        }
                        Toggle("End date", isOn: dateEnabled($draft.selection.endDate))
                        if draft.selection.endDate != nil {
                            DatePicker("Through", selection: dateValue($draft.selection.endDate), displayedComponents: .date)
                        }
                    } label: {
                        selectionLabel("Dates", count: (draft.selection.startDate == nil ? 0 : 1) + (draft.selection.endDate == nil ? 0 : 1))
                    }
                    .tint(AFColor.controlOn)
                    .environment(\.calendar, draft.calendar)
                    .environment(\.timeZone, draft.calendar.timeZone)
                    .afSettingsContentRow()
                } footer: {
                    if let message = draft.validationMessage {
                        Text(message).foregroundStyle(.red)
                            .accessibilityIdentifier("filter-validation")
                    } else {
                        Text("\(matchingCount) matching transactions. Applies to Dashboard and Transactions.")
                            .accessibilityIdentifier("filter-result-count")
                    }
                }
                SettingsSection {
                    // Reset is the last row of the form rather than a bottom-bar toolbar item or a bottom overlay:
                    // on iPhone Duo (folded, and unfolded landscape) both of those are laid out partway up the
                    // sheet, over the form rows. As a row it never covers content on any device.
                    Button {
                        draft = TransactionFilterDraft(.all, calendar: draft.calendar, locale: draft.locale)
                        editingID = nil
                    } label: {
                        Label("Reset filters", systemImage: "arrow.counterclockwise")
                            .foregroundStyle(AFColor.inkPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reset-filters")
                    .afSettingsRow()
                }
            }
            .afSettingsList()
            .accessibilityIdentifier("filter-list")
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: savedFilters.filters) { _, _ in
                if editingID != nil && savedFilters.filter(id: editingID) == nil { editingID = nil }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarMinimizationBehavior(.never, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: AFSymbol.close) { dismiss() }
                        .accessibilityIdentifier("cancel-filters")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply filters", systemImage: AFSymbol.confirm) {
                        guard let filter = draft.filter else { return }
                        apply(filter)
                    }
                    .disabled(draft.filter == nil)
                    .accessibilityIdentifier("apply-filters")
                }
            }
            .alert(editingID == nil || saveAsNew ? "Save filter" : "Update filter", isPresented: $isNamingFilter) {
                TextField("Name", text: $filterName)
                    .accessibilityIdentifier("saved-filter-name")
                Button("Cancel", role: .cancel) { }
                Button("Save & apply") { saveFilter() }
                    .disabled(filterName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("confirm-save-filter")
            }
            .alert("Couldn’t save filter", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            } message: { Text(errorMessage ?? "Please try again.") }
        }
        .afSheetHorizontalBars()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func saveFilter() {
        guard let filter = draft.filter else { return }
        do {
            let saved = try savedFilters.save(name: filterName, filter: filter, replacing: saveAsNew ? nil : editingID)
            appState.applySavedFilter(saved)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func apply(_ filter: TransactionFilter) {
        if let saved = savedFilters.filter(id: editingID), saved.filter == filter {
            appState.applySavedFilter(saved)
        } else {
            appState.transactionFilter = filter
            appState.selectedSpendingDay = nil
        }
        dismiss()
    }

    private func amountField(_ title: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            Text(title).font(AFFont.caption).foregroundStyle(AFColor.inkSecondary)
            TextField("Any", text: text)
                .keyboardType(.decimalPad)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func selectionLabel(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(count == 0 ? "All" : "\(count) selected").foregroundStyle(AFColor.inkSecondary)
        }
        .frame(minHeight: AFSpace.rowMinHeight)
    }

    private func selected<ID: Hashable>(_ id: ID, in values: Binding<Set<ID>>) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(id) }, set: { selected in
            if selected { values.wrappedValue.insert(id) } else { values.wrappedValue.remove(id) }
        })
    }

    private func dateEnabled(_ date: Binding<Date?>) -> Binding<Bool> {
        Binding(get: { date.wrappedValue != nil }, set: { date.wrappedValue = $0 ? Date() : nil })
    }

    private func dateValue(_ date: Binding<Date?>) -> Binding<Date> {
        Binding(get: { date.wrappedValue ?? Date() }, set: { date.wrappedValue = $0 })
    }
}

private struct FilterChoice: View {
    let title: String
    @Binding var isSelected: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: String, isSelected: Binding<Bool>) {
        self.title = title
        _isSelected = isSelected
    }

    var body: some View {
        Button { isSelected.toggle() } label: {
            HStack {
                Text(title).foregroundStyle(AFColor.inkPrimary)
                Spacer(minLength: AFSpace.s8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? AFColor.inkPrimary : AFColor.inkSecondary)
            }
            .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(.vertical, 0)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .environment(\.defaultMinListRowHeight, dynamicTypeSize.isAccessibilitySize ? 44 : 32)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
