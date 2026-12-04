import Foundation

public enum ImportMode: String, Sendable {
    case merge
    case replaceAll
}

public enum LocalStoreError: Error, LocalizedError {
    case unsupportedSchemaVersion(Int)
    case invalidBackupData(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "Backup uses newer schema version \(version), which this version of Risubs cannot read."
        case .invalidBackupData(let detail):
            return "Invalid backup JSON: \(detail)"
        }
    }
}

public struct LocalStore: Sendable {
    private static let allowedHostCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")

    public let baseDirectoryURL: URL

    public init(baseDirectoryURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.baseDirectoryURL = appSupport.appendingPathComponent("Risubs", isDirectory: true)
        }
    }

    public var databaseFileURL: URL {
        baseDirectoryURL.appendingPathComponent("subscriptions.json", isDirectory: false)
    }

    public var backupFileURL: URL {
        baseDirectoryURL.appendingPathComponent("subscriptions.json.bak", isDirectory: false)
    }

    public var iconsDirectoryURL: URL {
        baseDirectoryURL.appendingPathComponent("icons", isDirectory: true)
    }

    public func iconFileURL(for domain: String) -> URL {
        iconsDirectoryURL.appendingPathComponent("\(domain).png", isDirectory: false)
    }

    public func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        let attrs: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        if !fm.fileExists(atPath: baseDirectoryURL.path) {
            try fm.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true, attributes: attrs)
        }
        if !fm.fileExists(atPath: iconsDirectoryURL.path) {
            try fm.createDirectory(at: iconsDirectoryURL, withIntermediateDirectories: true, attributes: attrs)
        }
    }

    public func load() throws -> RisubsDatabase {
        let fm = FileManager.default
        guard fm.fileExists(atPath: databaseFileURL.path) else {
            return RisubsDatabase()
        }
        let data = try Data(contentsOf: databaseFileURL)
        return try decodeDatabase(data)
    }

    public func save(_ database: RisubsDatabase) throws {
        try ensureDirectoriesExist()
        let data = try exportJSON(database)
        try data.write(to: databaseFileURL, options: [.atomic])
    }

    public func exportJSON(_ database: RisubsDatabase) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(database.sanitized())
    }

    public func decodeBackup(_ data: Data) throws -> RisubsDatabase {
        do {
            return try decodeDatabase(data)
        } catch let error as LocalStoreError {
            throw error
        } catch {
            throw LocalStoreError.invalidBackupData(error.localizedDescription)
        }
    }

    public func applyImport(
        _ imported: RisubsDatabase,
        into existing: RisubsDatabase,
        mode: ImportMode
    ) throws -> (database: RisubsDatabase, added: Int, updated: Int) {
        let cleanedImport = imported.sanitized()
        let fm = FileManager.default

        switch mode {
        case .replaceAll:
            try ensureDirectoriesExist()
            if fm.fileExists(atPath: databaseFileURL.path) {
                if fm.fileExists(atPath: backupFileURL.path) {
                    try fm.removeItem(at: backupFileURL)
                }
                try fm.copyItem(at: databaseFileURL, to: backupFileURL)
            }
            try save(cleanedImport)
            return (cleanedImport, cleanedImport.subscriptions.count, 0)

        case .merge:
            var byId: [UUID: Subscription] = Dictionary(
                uniqueKeysWithValues: existing.subscriptions.map { ($0.id, $0) }
            )
            var added = 0
            var updated = 0

            for sub in cleanedImport.subscriptions {
                if let current = byId[sub.id] {
                    if sub.updatedAt >= current.updatedAt {
                        byId[sub.id] = sub
                        updated += 1
                    }
                } else {
                    byId[sub.id] = sub
                    added += 1
                }
            }

            let merged = RisubsDatabase(
                schemaVersion: RisubsDatabase.currentSchemaVersion,
                settings: existing.settings,
                subscriptions: Array(byId.values).sorted { $0.createdAt < $1.createdAt }
            )
            try save(merged)
            return (merged, added, updated)
        }
    }

    private func decodeDatabase(_ data: Data) throws -> RisubsDatabase {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(RisubsDatabase.self, from: data)
        guard decoded.schemaVersion <= RisubsDatabase.currentSchemaVersion else {
            throw LocalStoreError.unsupportedSchemaVersion(decoded.schemaVersion)
        }
        return decoded.sanitized()
    }

    // MARK: - URL & Public Host Validation

    public static func normalizedWebURL(from rawInput: String) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else {
            withScheme = "https://\(trimmed)"
        }
        guard
            let components = URLComponents(string: withScheme),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = components.host,
            !host.isEmpty
        else {
            return nil
        }
        return components.url
    }

    public static func normalizedPublicHost(from rawInput: String) -> String? {
        guard let url = normalizedWebURL(from: rawInput), let rawHost = url.host else {
            return nil
        }
        var host = rawHost.lowercased()
        if host.hasPrefix("www.") {
            host = String(host.dropFirst(4))
        }

        // Must be a public DNS hostname or public IPv4 (no IPv6, no localhost/private ranges)
        guard !host.isEmpty, host.contains("."), !host.contains(":"), !host.contains("..") else {
            return nil
        }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host.hasSuffix(".internal") {
            return nil
        }
        guard !host.hasPrefix("."), !host.hasSuffix("."), !host.hasPrefix("-"), !host.hasSuffix("-") else {
            return nil
        }

        guard host.unicodeScalars.allSatisfy({ allowedHostCharacters.contains($0) }) else {
            return nil
        }

        if isPrivateOrLoopbackIPv4(host) {
            return nil
        }
        return host
    }

    private static func isPrivateOrLoopbackIPv4(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else {
            return false
        }
        let a = octets[0], b = octets[1]
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 169 && b == 254 { return true }
        if a == 192 && b == 168 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 100 && (64...127).contains(b) { return true }
        return false
    }
}
