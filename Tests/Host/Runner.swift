import Foundation
import XCTest

@main
struct Runner {
    @MainActor
    static func main() throws {
        let suite = XCTestSuite(forTestCaseClass: BugChaserTests.self)
        suite.run()
        guard let result = suite.testRun, result.executionCount > 0, result.hasSucceeded else {
            exit(1)
        }
        print("Bug Chaser passed \(result.executionCount) unit tests")
        guard let seed = UInt64(CommandLine.arguments.dropFirst().first ?? "20261224") else {
            print("error: specify a decimal seed")
            exit(2)
        }
        var fuzz = FunctionalFuzz(seed: seed)
        fuzz.run()
    }
}
