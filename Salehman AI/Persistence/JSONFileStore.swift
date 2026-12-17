import Foundation

nonisolated final class JSONFileStore<T: Codable> {
    private let fileURL: URL
    private let fileManager = FileManager.default

    init(filename: String, baseDirectory: URL? = nil) {
        let base = baseDirectory
            ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory)
                .appendingPathComponent("SalehmanStudy", isDirectory: true)
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        self.fileURL = base.appendingPathComponent(filename)
    }

    func load(defaultValue: T) -> T {
        guard let data = try? Data(contentsOf: fileURL) else { return defaultValue }
        if let decoded = try? JSONDecoder().decode(T.self, from: data) { return decoded }

        let aside = fileURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
        try? fileManager.moveItem(at: fileURL, to: aside)
        return defaultValue
    }

    /// Atomically write `value` as JSON.
    nonisolated func save(_ value: T) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: fileURL, options: .atomic)
    }
}
