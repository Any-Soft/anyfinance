import Foundation
import Observation

struct SavedTransactionFilter: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var filter: TransactionFilter

    /// Native side bars display symbols. Use a readable initial while retaining the full button title.
    var shortcutSymbol: String {
        let normalized = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        guard let initial = normalized.unicodeScalars.first(where: {
            (97...122).contains($0.value) || (48...57).contains($0.value)
        }) else { return "bookmark" }
        return "\(initial).circle"
    }
}

/// App-wide local preferences. Demo and previews use memory only; live scenes share one store.
@MainActor
@Observable
final class SavedFilterStore {
    private(set) var filters: [SavedTransactionFilter] = []
    private(set) var loadError: String?
    private let defaults: UserDefaults?
    private let calendar: Calendar
    static let storageKey = "savedTransactionFilters.v1"

    init(defaults: UserDefaults? = nil, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        if let data = defaults?.data(forKey: Self.storageKey) {
            do {
                filters = try JSONDecoder().decode([SavedTransactionFilter].self, from: data)
            } catch {
                loadError = "Saved filters couldn’t be loaded. Your saved data has been kept."
            }
        }
    }

    func filter(id: UUID?) -> SavedTransactionFilter? {
        filters.first { $0.id == id }
    }

    @discardableResult
    func save(name: String, filter: TransactionFilter, replacing id: UUID? = nil) throws -> SavedTransactionFilter {
        guard filter.isActive, filter.hasValidBounds(calendar: calendar) else { throw Failure.emptyFilter }
        let name = try validatedName(name, excluding: id)
        var updated = filters
        let saved = SavedTransactionFilter(id: id ?? UUID(), name: name, filter: filter)
        if let id {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { throw Failure.missing }
            updated[index] = saved
        } else {
            updated.append(saved)
        }
        try persist(updated)
        return saved
    }

    func rename(_ id: UUID, to name: String) throws {
        guard let saved = filter(id: id) else { throw Failure.missing }
        try save(name: name, filter: saved.filter, replacing: id)
    }

    func delete(_ id: UUID) throws {
        try persist(filters.filter { $0.id != id })
    }

    private func validatedName(_ input: String, excluding id: UUID?) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Failure.emptyName }
        guard !filters.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            throw Failure.duplicateName
        }
        return name
    }

    private func persist(_ updated: [SavedTransactionFilter]) throws {
        guard loadError == nil else { throw Failure.unavailable }
        let data = try JSONEncoder().encode(updated)
        defaults?.set(data, forKey: Self.storageKey)
        filters = updated
    }

    enum Failure: LocalizedError {
        case emptyName, duplicateName, emptyFilter, missing, unavailable
        var errorDescription: String? {
            switch self {
            case .emptyName: "Give this filter a name."
            case .duplicateName: "A saved filter already uses that name. Choose another name."
            case .emptyFilter: "Choose at least one valid filter to save."
            case .missing: "This saved filter no longer exists. Save it as a new filter."
            case .unavailable: "Saved filters couldn’t be loaded. Restart the app before making changes."
            }
        }
    }
}
