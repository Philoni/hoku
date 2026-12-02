import Foundation

/// Bridges at other places, such as an office. `bridge.json` stays the home bridge:
/// Siri, the Control Center extension and older builds read only that file, so home
/// keeps working unchanged while Hoku is somewhere else.
public enum ExtraBridgeStore {
    static func file(in directory: URL) -> URL { directory.appending(path: "extra-bridges.json") }

    /// Only a missing file means "none". Anything else throws, so that a file that can't
    /// be read right now is never taken for empty and overwritten with it.
    public static func load(from directory: URL = CredentialStore.directory) throws -> [BridgeCredentials] {
        let data: Data
        do {
            data = try Data(contentsOf: file(in: directory))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return try JSONDecoder().decode([BridgeCredentials].self, from: data)
    }

    /// Adds the bridge, or replaces the entry with the same ID (pairing again, new address).
    @discardableResult
    public static func upsert(_ credentials: BridgeCredentials, in directory: URL = CredentialStore.directory) throws -> [BridgeCredentials] {
        var bridges = try load(from: directory)
        if let index = bridges.firstIndex(where: { $0.isSameBridge(as: credentials) }) {
            var updated = credentials
            updated.label = credentials.label ?? bridges[index].label
            bridges[index] = updated
        } else {
            bridges.append(credentials)
        }
        try save(bridges, in: directory)
        return bridges
    }

    /// An empty name goes back to the bridge's own name.
    @discardableResult
    public static func rename(bridgeID: String, to label: String, in directory: URL = CredentialStore.directory) throws -> [BridgeCredentials] {
        var bridges = try load(from: directory)
        guard let index = bridges.firstIndex(where: { $0.bridgeID.lowercased() == bridgeID.lowercased() }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        bridges[index].label = trimmed.isEmpty ? nil : trimmed
        try save(bridges, in: directory)
        return bridges
    }

    @discardableResult
    public static func remove(bridgeID: String, in directory: URL = CredentialStore.directory) throws -> [BridgeCredentials] {
        let bridges = try load(from: directory).filter { $0.bridgeID.lowercased() != bridgeID.lowercased() }
        if bridges.isEmpty {
            do {
                try FileManager.default.removeItem(at: file(in: directory))
            } catch CocoaError.fileNoSuchFile {}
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

    var placeName: String? { label ?? name }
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

    /// Being connected says nothing about where the Mac is: a VPN in the router can keep
    /// the bridge of the other place reachable, in both directions. So with more than
    /// one place Hoku keeps looking, and only trusts mDNS, which stays in the local network.
    public static func shouldLook(isOffline: Bool, hasOtherPlaces: Bool) -> Bool {
        isOffline || hasOtherPlaces
    }

    /// The bridge to switch to, or nil to stay on `current`.
    public static func switchTarget(
        from current: BridgeCredentials,
        home: BridgeCredentials?,
        extras: [BridgeCredentials],
        found: [DiscoveredBridge]
    ) -> BridgeCredentials? {
        guard let choice = pick(home: home, extras: extras, found: found),
              !(choice.isSameBridge(as: current) && choice.host == current.host)
        else { return nil }
        return choice
    }
}
