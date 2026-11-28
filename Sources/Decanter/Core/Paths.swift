import Foundation

struct DecanterError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Everything lives in ~/Library/Application Support/Decanter.
enum Paths {
    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ensure(base.appendingPathComponent("Decanter", isDirectory: true))
    }

    static var runtimes: URL { ensure(root.appendingPathComponent("Runtimes", isDirectory: true)) }
    static var bottles: URL { ensure(root.appendingPathComponent("Bottles", isDirectory: true)) }

    @discardableResult
    static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
