/// Safe Settings messages that never expose model prompts or transaction descriptions.
enum CategorizationIssue: Equatable, Sendable {
    case schema, unavailable, rateLimited, timeout, rejected, generation, storage

    var message: String {
        switch self {
        case .storage: "AI tagging couldn’t read or save tags on this device. Please try again."
        case .schema: "AI tagging couldn't prepare its response format. Try updating AnyFinance."
        case .unavailable: "Apple Intelligence isn't ready right now. Try tagging again when the on-device model is available."
        case .rateLimited: "Apple Intelligence is busy. Try tagging again in a little while."
        case .timeout: "Apple Intelligence took too long to respond. Try tagging again."
        case .rejected: "Apple Intelligence couldn't process some transactions. You can retry or tag them yourself."
        case .generation:
            #if targetEnvironment(simulator)
            "Apple Intelligence couldn't run in this simulator. Test AI tagging on a compatible iPhone. Your manual tags and saved rules still work."
            #else
            "Apple Intelligence couldn't finish tagging. Try again; your existing tags are safe."
            #endif
        }
    }
}
