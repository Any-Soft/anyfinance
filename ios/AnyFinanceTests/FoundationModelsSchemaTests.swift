import Foundation
import FoundationModels
import Testing
@testable import AnyFinance

/// Validates the real framework schema without requiring model assets or performing inference.
@Suite("Foundation Models response schema")
struct FoundationModelsSchemaTests {
    @Test(arguments: [1, 2, 12, 24])
    func nestedTagTypesAreRegisteredOnlyOnce(batchSize: Int) throws {
        _ = try FoundationModelsCategorizer.schema(tagNames: ["Dining", "Groceries", "Transport"], batchSize: batchSize)
    }

    @Test func aSingleAllowedTagStillBuilds() throws {
        _ = try FoundationModelsCategorizer.schema(tagNames: ["Dining"], batchSize: 1)
    }
}
