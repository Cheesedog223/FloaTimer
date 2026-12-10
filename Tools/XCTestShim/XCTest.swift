// Minimal XCTest-compatible shim so the unit tests can run on a machine that
// has only the Command Line Tools (which ship no XCTest). Under Xcode the real
// XCTest is used and this file is not compiled. Only the API surface used by
// FloaTimerTests is provided.
@_exported import Foundation  // real XCTest re-exports Foundation too

open class XCTestCase: NSObject {
    public required override init() {}
    open func setUp() {}
    open func tearDown() {}
}

public struct XCTFailure: Sendable {
    public let message: String
    public let file: String
    public let line: UInt
}

public final class XCTShimRecorder: @unchecked Sendable {
    public static let shared = XCTShimRecorder()
    private let lock = NSLock()
    private var failures: [XCTFailure] = []

    public func record(_ message: String, file: StaticString, line: UInt) {
        lock.withLock {
            failures.append(XCTFailure(message: message, file: "\(file)", line: line))
        }
    }

    /// Returns and clears failures recorded since the last drain.
    public func drain() -> [XCTFailure] {
        lock.withLock {
            defer { failures.removeAll() }
            return failures
        }
    }
}

public struct XCTSkip: Error {
    public init(_ message: String = "") {}
}

private func fail(_ message: String, _ userMessage: String, file: StaticString, line: UInt) {
    let full = userMessage.isEmpty ? message : "\(message) - \(userMessage)"
    XCTShimRecorder.shared.record(full, file: file, line: line)
}

private func evaluate<T>(
    _ expression: () throws -> T, file: StaticString, line: UInt, message: () -> String
) -> T? {
    do {
        return try expression()
    } catch {
        fail("threw error \"\(error)\"", message(), file: file, line: line)
        return nil
    }
}

public func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    fail("XCTFail", message, file: file, line: line)
}

public func XCTAssertTrue(
    _ expression: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate(expression, file: file, line: line, message: message) else { return }
    if !value { fail("XCTAssertTrue failed", message(), file: file, line: line) }
}

public func XCTAssertFalse(
    _ expression: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate(expression, file: file, line: line, message: message) else { return }
    if value { fail("XCTAssertFalse failed", message(), file: file, line: line) }
}

public func XCTAssertNil(
    _ expression: @autoclosure () throws -> Any?, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate(expression, file: file, line: line, message: message) else { return }
    if let value { fail("XCTAssertNil failed: \"\(value)\"", message(), file: file, line: line) }
}

public func XCTAssertNotNil(
    _ expression: @autoclosure () throws -> Any?, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let value = evaluate(expression, file: file, line: line, message: message) else { return }
    if value == nil { fail("XCTAssertNotNil failed", message(), file: file, line: line) }
}

public func XCTAssertEqual<T: Equatable>(
    _ expression1: @autoclosure () throws -> T, _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    guard let a = evaluate(expression1, file: file, line: line, message: message),
          let b = evaluate(expression2, file: file, line: line, message: message) else { return }
    if a != b {
        fail("XCTAssertEqual failed: (\"\(a)\") is not equal to (\"\(b)\")", message(), file: file, line: line)
    }
}

public func XCTAssertNotEqual<T: Equatable>(
    _ expression1: @autoclosure () throws -> T, _ expression2: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line
) {
    guard let a = evaluate(expression1, file: file, line: line, message: message),
          let b = evaluate(expression2, file: file, line: line, message: message) else { return }
    if a == b {
        fail("XCTAssertNotEqual failed: (\"\(a)\") is equal to (\"\(b)\")", message(), file: file, line: line)
    }
}

public func XCTAssertEqual<T: FloatingPoint>(
    _ expression1: @autoclosure () throws -> T, _ expression2: @autoclosure () throws -> T,
    accuracy: T, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    guard let a = evaluate(expression1, file: file, line: line, message: message),
          let b = evaluate(expression2, file: file, line: line, message: message) else { return }
    if abs(a - b) > accuracy {
        fail("XCTAssertEqual failed: (\"\(a)\") is not equal to (\"\(b)\") +/- (\"\(accuracy)\")",
             message(), file: file, line: line)
    }
}

public struct XCTUnwrapError: Error {}

public func XCTUnwrap<T>(
    _ expression: @autoclosure () throws -> T?, _ message: @autoclosure () -> String = "",
    file: StaticString = #filePath, line: UInt = #line
) throws -> T {
    if let value = try expression() { return value }
    fail("XCTUnwrap failed: expected non-nil", message(), file: file, line: line)
    throw XCTUnwrapError()
}
