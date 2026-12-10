// Test runner for the XCTest shim. `test.sh` generates `registerAllTests()`
// from the test sources (Swift test methods aren't visible to the ObjC runtime,
// so discovery is done by scanning for `func test…()`).
import Foundation
import XCTest

struct RegisteredTest {
    let suite: String
    let name: String
    let body: @MainActor () throws -> Void
}

@MainActor
enum XCTShimRunner {
    static var tests: [RegisteredTest] = []

    static func register(_ suite: String, _ name: String, _ body: @escaping @MainActor () throws -> Void) {
        tests.append(RegisteredTest(suite: suite, name: name, body: body))
    }

    static func run() -> Int32 {
        var passed = 0
        var failed = 0
        var currentSuite = ""

        for test in tests {
            if test.suite != currentSuite {
                currentSuite = test.suite
                print("Suite \(currentSuite)")
            }
            do {
                try test.body()
            } catch is XCTSkip {
                print("  ⊘ \(test.name) skipped")
                continue
            } catch {
                XCTShimRecorder.shared.record("threw \(error)", file: #filePath, line: #line)
            }
            let failures = XCTShimRecorder.shared.drain()
            if failures.isEmpty {
                passed += 1
                print("  ✓ \(test.name)")
            } else {
                failed += 1
                print("  ✗ \(test.name)")
                for failure in failures {
                    print("      \(failure.file):\(failure.line): \(failure.message)")
                }
            }
        }

        print("\n\(passed + failed) tests, \(passed) passed, \(failed) failed")
        return failed == 0 ? 0 : 1
    }
}

@MainActor
func mainEntry() -> Int32 {
    registerAllTests()
    return XCTShimRunner.run()
}

exit(MainActor.assumeIsolated { mainEntry() })
