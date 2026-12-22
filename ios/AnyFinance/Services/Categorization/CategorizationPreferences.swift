import Foundation

/// Non-secret automatic tagging preference. Historical retagging always requires an explicit action.
protocol CategorizationPreferences: Sendable {
    var isAIEnabled: Bool { get nonmutating set }
}

final class UserDefaultsCategorizationPreferences: CategorizationPreferences, @unchecked Sendable {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    var isAIEnabled: Bool {
        get { defaults.object(forKey: "categorization.aiEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "categorization.aiEnabled") }
    }
}

final class InMemoryCategorizationPreferences: CategorizationPreferences, @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool
    init(isAIEnabled: Bool = true) { enabled = isAIEnabled }
    var isAIEnabled: Bool {
        get { lock.withLock { enabled } }
        set { lock.withLock { enabled = newValue } }
    }
}
