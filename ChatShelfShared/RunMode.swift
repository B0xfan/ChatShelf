import Foundation

/// How this launch runs. Test runs never load WhatsApp, never save to the real shelf file,
/// and never ask for notification permission.
enum RunMode: Equatable {
    case real
    case test

    static let current: RunMode = {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--selftest") || arguments.contains("--shots") || isUnitTestHost { return .test }
        return .real
    }()

    static var isUnitTestHost: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil
    }

    /// A throwaway shelf file for one test run.
    static func testFile() -> ShelfFile {
        ShelfFile(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("ChatShelf-test-\(UUID().uuidString)", isDirectory: true))
    }
}
