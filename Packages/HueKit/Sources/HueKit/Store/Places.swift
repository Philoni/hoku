import Foundation

/// Bridges at other places, such as an office. `bridge.json` stays the home bridge:
/// Siri, the Control Center extension and older builds read only that file, so home
/// keeps working unchanged while Hoku is somewhere else.
public enum ExtraBridgeStore {
    static func file(in directory: URL) -> URL { directory.appending(path: "extra-bridges.json") }

    public static func load(from directory: URL = CredentialStore.directory) -> [BridgeCredentials] {
        guard let data = try? Data(contentsOf: file(in: directory)) else { return [] }
        return (try? JSONDecoder().decode([BridgeCredentials].self, from: data)) ?? []
    }

    /// Adds the bridge, or replaces the entry with the same ID (pairing again, new address).
    @discardableResult
    public static func upsert(_ credentials: BridgeCredentials, in directory: URL = CredentialStore.directory) throws -> [BridgeCredentials] {
        var bridges = load(from: directory)
        if let index = bridges.firstIndex(where: { $0.isSameBridge(as: credentials) }) {
            bridges[index] = credentials
        } else {
            bridges.append(credentials)
        }
        try save(bridges, in: directory)
        return bridges
    }

    @discardableResult
    public static func remove(bridgeID: String, in directory: URL = CredentialStore.directory) throws -> [BridgeCredentials] {
        let bridges = load(from: directory).filter { $0.bridgeID.lowercased() != bridgeID.lowercased() }
        if bridges.isEmpty {
            try? FileManager.default.removeItem(at: file(in: directory))
        } else {
            try save(bridges, in: directory)
        }
        return bridges
    }

    static func save(_ bridges: [BridgeCredentials], in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try CredentialStore.writeRestricted(try encoder.encode(bridges), to: file(in: directory))
    }
}

public extension BridgeCredentials {
    func isSameBridge(as other: BridgeCredentials) -> Bool {
        bridgeID.lowercased() == other.bridgeID.lowercased()
    }
}

/// Which known bridge Hoku should talk to, given what answered on the network.
public enum PlaceChoice {
    /// Home wins whenever it is there; otherwise the first other place found. The
    /// result carries the address the bridge answered on, which may be new (DHCP).
    public static func pick(
        home: BridgeCredentials?,
        extras: [BridgeCredentials],
        found: [DiscoveredBridge]
    ) -> BridgeCredentials? {
        for candidate in [home].compactMap({ $0 }) + extras {
            guard let match = found.first(where: { $0.id == candidate.bridgeID.lowercased() }) else { continue }
            var updated = candidate
            updated.host = match.host
            return updated
        }
        return nil
    }
}
