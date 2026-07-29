import Foundation

enum FileReceiver {
    /// Writes an incoming file payload straight to ~/Downloads. Adds a
    /// numeric suffix on name collision instead of overwriting.
    static func save(_ data: Data, name: String) throws -> URL {
        let downloads = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads", isDirectory: true)
        let ext = (name as NSString).pathExtension
        let base = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))

        var url = downloads.appendingPathComponent(name)
        var counter = 1
        while FileManager.default.fileExists(atPath: url.path) {
            let candidate = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            url = downloads.appendingPathComponent(candidate)
            counter += 1
        }

        try data.write(to: url, options: .atomic)
        return url
    }
}
