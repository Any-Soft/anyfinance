import Foundation

struct TagPickerRow: Identifiable, Hashable, Sendable {
    let tagID: CategoryID
    let pill: TagPillModel
    let isSelected: Bool
    var id: CategoryID { tagID }
}

/// A flat multi-select picker. Display order is stable while the user selects tags.
struct TagPickerModel: Hashable, Sendable {
    private(set) var selection: [CategoryID]

    init(selection: [CategoryID], categories: [Category]) {
        let known = Set(categories.map(\.id))
        self.selection = Transaction.unique(selection).filter { known.contains($0) }
    }

    func isSelected(_ id: CategoryID) -> Bool { selection.contains(id) }

    mutating func toggle(_ id: CategoryID) {
        if let index = selection.firstIndex(of: id) { selection.remove(at: index) }
        else { selection.append(id) }
    }

    mutating func clear() { selection = [] }

    func rows(categories: [Category]) -> [TagPickerRow] {
        categories.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map {
            TagPickerRow(tagID: $0.id, pill: TagPillModel(category: $0), isSelected: isSelected($0.id))
        }
    }
}
