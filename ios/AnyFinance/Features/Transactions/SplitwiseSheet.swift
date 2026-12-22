import SwiftUI

/// "Add to Splitwise": who to split with, who paid, how, and an optional note and Splitwise category. Everything it
/// shows comes from `SplitwiseSheetModel` (validation, shares, messages). Monochrome: Splitwise's categories are not our
/// tags, so no tag colors here.
struct SplitwiseSheet: View {
    @Bindable var model: SplitwiseSheetModel
    /// Switches to the by-hand sheet (carrying the typed details) after a refused key or a restricted plan.
    var onUseManual: (SplitwiseAddMode.Reason) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                switch model.loadState {
                case .loading:
                    HStack(spacing: AFSpace.s8) {
                        ProgressView()
                        Text("Loading your Splitwise groups and friends…")
                            .font(AFFont.callout)
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                    .afListRow()
                case .failed(let message):
                    Section {
                        Label(message, systemImage: AFSymbol.attention)
                            .font(AFFont.callout)
                            .afListRow()
                        Button {
                            Task { await model.load() }
                        } label: {
                            Label("Try again", systemImage: AFSymbol.sync)
                        }
                        .afListRow()
                        manualFallbackButton
                    }
                case .loaded:
                    expenseSection
                    audienceSection
                    if model.participants.count >= 2 {
                        payerSection
                        splitSection
                    }
                    detailsSection
                    if let message = model.errorMessage {
                        Section {
                            Label(message, systemImage: AFSymbol.attention)
                                .font(AFFont.callout)
                                .afListRow()
                            manualFallbackButton
                        }
                    }
                }
            }
            .font(AFFont.body)
            .afGroupedList()
            .navigationTitle("Add to Splitwise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Cancel", systemImage: AFSymbol.close) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { if await model.submit() { dismiss() } }
                    } label: {
                        Label(model.isSubmitting ? "Adding…" : "Add", systemImage: AFSymbol.splitwiseAdd)
                    }
                    .disabled(!model.canSubmit)
                }
            }
            .task { await model.load() }
        }
    }

    // MARK: Sections

    /// Offered only after a 401 or 403: add it by hand instead, keeping what was typed.
    @ViewBuilder private var manualFallbackButton: some View {
        if let reason = model.fallbackReason {
            Button { onUseManual(reason) } label: {
                Label("Add by hand instead", systemImage: AFSymbol.openExternal)
            }
            .afListRow()
        }
    }

    private var expenseSection: some View {
        Section {
            TextField("Description", text: $model.descriptionText)
                .afListRow()
            LabeledContent(model.currencyCode) {
                TextField("0.00", text: $model.costText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            .afListRow()
            LabeledContent("Date") {
                Text(model.date.formatted(date: .abbreviated, time: .omitted))
                    .foregroundStyle(AFColor.inkSecondary)
            }
            .afListRow()
        } header: {
            SectionHeader("Expense")
        }
    }

    private var audienceSection: some View {
        Section {
            Picker("Split with", selection: Binding(get: { model.audience }, set: { model.setAudience($0) })) {
                ForEach(SplitwiseSheetModel.Audience.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .afListRow()

            SearchField(text: $model.query, prompt: model.audience == .group ? "Search groups" : "Search friends")
                .afListContentRow()

            if model.audience == .group {
                let sections = model.groupSections
                if sections.isEmpty {
                    emptyNote(model.groups.isEmpty ? "You aren't in any Splitwise groups." : "No group matches.")
                }
                recentFirst(sections, restTitle: "Other groups") { group in
                    choiceRow(
                        title: group.name,
                        subtitle: "\(group.members.count) people",
                        isSelected: model.selectedGroupID == group.id
                    ) { model.selectGroup(group.id) }
                }
            } else {
                let sections = model.friendSections
                if sections.isEmpty {
                    emptyNote(model.friends.isEmpty ? "You have no Splitwise friends yet." : "No friend matches.")
                }
                recentFirst(sections, restTitle: "Other friends") { friend in
                    choiceRow(
                        title: friend.displayName, subtitle: nil,
                        isSelected: model.selectedFriendIDs.contains(friend.id)
                    ) { model.toggleFriend(friend.id) }
                }
            }
        } header: {
            SectionHeader("Split with")
        } footer: {
            Text(model.audience == .group
                 ? "Everyone in the group is part of the split, you included."
                 : "Pick one or more friends. This makes an expense outside any group.")
        }
    }

    private var payerSection: some View {
        Section {
            Picker(selection: Binding(get: { model.payerID ?? 0 }, set: { model.setPayer($0) })) {
                ForEach(model.shareRows) { Text($0.name).tag($0.id) }
            } label: {
                Label("Paid by", systemImage: AFSymbol.accounts)
            }
            .afListRow()
        } header: {
            SectionHeader("Who paid")
        }
    }

    private var splitSection: some View {
        Section {
            Picker("Split", selection: Binding(get: { model.method }, set: { model.setMethod($0) })) {
                ForEach(SplitwiseSplitMethod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .afListRow()

            ForEach(model.shareRows) { row in
                HStack(spacing: AFSpace.s12) {
                    Text(row.name)
                        .foregroundStyle(AFColor.inkPrimary)
                    Spacer(minLength: AFSpace.s8)
                    switch model.method {
                    case .equal:
                        owed(row)
                    case .exact:
                        TextField("0.00", text: Binding(
                            get: { model.exactAmount(for: row.id) }, set: { model.setExactAmount($0, for: row.id) }
                        ))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 96)
                    case .percent:
                        TextField("0", text: Binding(
                            get: { model.percent(for: row.id) }, set: { model.setPercent($0, for: row.id) }
                        ))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 72)
                        Text("%").foregroundStyle(AFColor.inkSecondary)
                        owed(row)
                    }
                }
                .afListRow()
            }
        } header: {
            SectionHeader("Split")
        } footer: {
            if let message = model.validationMessage {
                Label(message, systemImage: AFSymbol.attention)
                    .font(AFFont.footnote)
            } else if model.usesEqualGroupShape {
                Text("Splitwise divides it equally among the group.")
            } else {
                Text("Shares add up to the total.")
            }
        }
    }

    private var detailsSection: some View {
        Section {
            TextField("Note (optional)", text: $model.note, axis: .vertical)
                .lineLimit(1...4)
                .afListRow()
            if !model.categorySections.isEmpty {
                NavigationLink {
                    SplitwiseCategoryPicker(model: model)
                } label: {
                    LabeledContent("Category") {
                        Text(model.categoryName ?? "None")
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                }
                .afListRow()
            }
        } header: {
            SectionHeader("Details")
        } footer: {
            Text("The category is Splitwise's own, not one of your tags.")
        }
    }

    // MARK: Parts

    @ViewBuilder private func owed(_ row: SplitwiseSheetModel.ShareRow) -> some View {
        Text(row.owedText ?? "\u{2013}")
            .monospacedDigit()
            .foregroundStyle(row.owedText == nil ? AFColor.inkTertiary : AFColor.inkPrimary)
            .accessibilityLabel(row.owedText.map { "\(row.name) owes \($0)" } ?? "\(row.name), amount not set")
    }

    /// Recent choices under their own heading, then the rest. With nothing recent the list has no headings.
    @ViewBuilder private func recentFirst<Item: Identifiable, Row: View>(
        _ sections: SplitwiseRecents.Sections<Item>, restTitle: String, @ViewBuilder row: @escaping (Item) -> Row
    ) -> some View {
        if !sections.recent.isEmpty {
            subheader("Recent")
            ForEach(sections.recent, content: row)
            if !sections.others.isEmpty { subheader(restTitle) }
        }
        ForEach(sections.others, content: row)
    }

    private func subheader(_ title: String) -> some View {
        CapsHeader(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, AFSpace.s8)
            .listRowBackground(AFColor.bgElevated)
            .listRowSeparator(.hidden)
    }

    private func emptyNote(_ text: String) -> some View {
        Text(text)
            .font(AFFont.callout)
            .foregroundStyle(AFColor.inkSecondary)
            .afListRow()
    }

    private func choiceRow(title: String, subtitle: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AFSpace.s12) {
                VStack(alignment: .leading, spacing: AFSpace.s4) {
                    Text(title).foregroundStyle(AFColor.inkPrimary)
                    if let subtitle {
                        Text(subtitle).font(AFFont.footnote).foregroundStyle(AFColor.inkSecondary)
                    }
                }
                Spacer(minLength: AFSpace.s8)
                if isSelected {
                    Image(systemName: AFSymbol.confirm)
                        .foregroundStyle(AFColor.inkPrimary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .afListRow()
    }
}

/// Splitwise's categories, monochrome. Only subcategories can be chosen (a parent is not valid on create).
private struct SplitwiseCategoryPicker: View {
    @Bindable var model: SplitwiseSheetModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Button {
                model.categoryID = nil
                dismiss()
            } label: {
                row("None", isSelected: model.categoryID == nil)
            }
            .buttonStyle(.plain)
            .afListRow()

            ForEach(model.categorySections) { section in
                Section {
                    ForEach(section.items) { item in
                        Button {
                            model.categoryID = item.id
                            dismiss()
                        } label: {
                            row(item.name, isSelected: model.categoryID == item.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.categoryID == item.id ? .isSelected : [])
                        .afListRow()
                    }
                } header: {
                    SectionHeader(section.title)
                }
            }
        }
        .font(AFFont.body)
        .afGroupedList()
        .navigationTitle("Category")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, isSelected: Bool) -> some View {
        HStack {
            Text(title).foregroundStyle(AFColor.inkPrimary)
            Spacer(minLength: AFSpace.s8)
            if isSelected {
                Image(systemName: AFSymbol.confirm).foregroundStyle(AFColor.inkPrimary).accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

#Preview("Add to Splitwise") {
    let environment = AppEnvironment.preview()
    let transaction = PreviewData.snapshot.transactions[0]
    SplitwiseSheet(model: SplitwiseSheetModel(
        transactionID: transaction.id, merchant: transaction.merchant, amount: transaction.amount,
        currencyCode: transaction.currencyCode, date: transaction.postedDate,
        controller: PreviewSplitwise.connected(), onCreated: { _ in }
    ))
    .environment(environment.splitwise)
}

/// Preview-only: a controller already connected as the fictional demo user, with the fake client.
@MainActor
enum PreviewSplitwise {
    static func connected() -> SplitwiseController {
        let store = InMemorySplitwiseStore()
        if let key = FakeSplitwiseClient.demoKey {
            try? store.saveKey(key)
            try? store.saveProfile(FakeSplitwiseClient.demoUser.profile)
        }
        return SplitwiseController(secrets: store, makeClient: { _ in FakeSplitwiseClient() })
    }
}
