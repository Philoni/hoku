import Foundation
import Network
import Testing
@testable import HueKit

@Suite struct PlacesTests {
    let home = BridgeCredentials(bridgeID: "001788fffe000001", host: "home.invalid", applicationKey: "home-key")
    let office = BridgeCredentials(bridgeID: "001788FFFE000002", host: "office.invalid", applicationKey: "office-key")

    func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "hoku-places-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @Test func storesExtrasApartFromHome() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(try ExtraBridgeStore.load(from: directory).isEmpty)

        try ExtraBridgeStore.upsert(office, in: directory)
        #expect(try ExtraBridgeStore.load(from: directory) == [office])
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "bridge.json").path))

        let attributes = try FileManager.default.attributesOfItem(atPath: ExtraBridgeStore.file(in: directory).path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func pairingAgainReplacesTheEntry() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ExtraBridgeStore.upsert(office, in: directory)
        var moved = office
        moved.bridgeID = office.bridgeID.lowercased()
        moved.host = "office-moved.example.com"
        let bridges = try ExtraBridgeStore.upsert(moved, in: directory)
        #expect(bridges.count == 1)
        #expect(bridges.first?.host == "office-moved.example.com")
    }

    @Test func removingTheLastExtraDeletesTheFile() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ExtraBridgeStore.upsert(office, in: directory)
        try ExtraBridgeStore.remove(bridgeID: "001788fffe000002", in: directory)
        #expect(!FileManager.default.fileExists(atPath: ExtraBridgeStore.file(in: directory).path))
    }

    @Test func renamingKeepsTheNameWhenPairingAgain() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ExtraBridgeStore.upsert(office, in: directory)
        try ExtraBridgeStore.rename(bridgeID: "001788fffe000002", to: "  Office ", in: directory)
        var paired = office
        paired.applicationKey = "new-key"
        let bridges = try ExtraBridgeStore.upsert(paired, in: directory)
        #expect(bridges.first?.label == "Office")
        #expect(bridges.first?.applicationKey == "new-key")
    }

    @Test func emptyNameGoesBackToTheBridgeName() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var named = office
        named.name = "Hue Bridge"
        try ExtraBridgeStore.upsert(named, in: directory)
        try ExtraBridgeStore.rename(bridgeID: office.bridgeID, to: "Office", in: directory)
        let bridges = try ExtraBridgeStore.rename(bridgeID: office.bridgeID, to: " ", in: directory)
        #expect(bridges.first?.placeName == "Hue Bridge")
    }

    /// An unreadable file must never be taken for empty: that would delete every key in it.
    @Test func unreadableFileIsNeverOverwritten() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try ExtraBridgeStore.upsert(office, in: directory)
        let file = ExtraBridgeStore.file(in: directory)
        let broken = Data("[{\"bridgeID\":".utf8)
        try broken.write(to: file)
        #expect(throws: (any Error).self) { try ExtraBridgeStore.upsert(office, in: directory) }
        #expect(throws: (any Error).self) { try ExtraBridgeStore.remove(bridgeID: office.bridgeID, in: directory) }
        #expect(throws: (any Error).self) { try ExtraBridgeStore.rename(bridgeID: office.bridgeID, to: "x", in: directory) }
        #expect(try Data(contentsOf: file) == broken)
    }

    @Test func renamingAnUnknownPlaceThrows() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: (any Error).self) { try ExtraBridgeStore.rename(bridgeID: "ff", to: "x", in: directory) }
    }

    /// Names and rooms are saved from the store, so nothing of home may survive the switch.
    @MainActor @Test func switchingBridgesDropsTheOldState() throws {
        let store = HueStore()
        store.connect(home)
        try store.load(HueStoreTests.fixture())
        #expect(!store.entitySnapshot.rooms.isEmpty)
        store.connect(home)
        #expect(!store.entitySnapshot.rooms.isEmpty)
        store.connect(office)
        #expect(store.entitySnapshot.rooms.isEmpty)
        #expect(store.lastSync == nil)
        store.disconnect()
    }

    func found(_ id: String, at host: String) -> DiscoveredBridge {
        DiscoveredBridge(id: id, host: host, name: "Hue Bridge", modelID: nil)
    }

    @Test func homeWinsWhenBothAnswer() {
        let choice = PlaceChoice.pick(home: home, extras: [office], found: [
            found("001788fffe000002", at: "office.example.com"), found("001788fffe000001", at: "192.168.1.20"),
        ])
        #expect(choice?.bridgeID == home.bridgeID)
    }

    @Test func takesTheOtherPlaceWithItsCurrentAddress() {
        let choice = PlaceChoice.pick(home: home, extras: [office], found: [found("001788fffe000002", at: "office-new.example.com")])
        #expect(choice?.applicationKey == "office-key")
        #expect(choice?.host == "office-new.example.com")
    }

    @Test func unknownBridgesAreIgnored() {
        #expect(PlaceChoice.pick(home: home, extras: [office], found: [found("001788fffe0000ff", at: "other.example.com")]) == nil)
    }

    /// Back home, the office bridge still answers through the router's VPN; mDNS sees only home.
    @Test func switchesHomeWhileTheOfficeStillAnswers() {
        let target = PlaceChoice.switchTarget(from: office, home: home, extras: [office], found: [
            found("001788fffe000001", at: "home.example.com"),
        ])
        #expect(target?.bridgeID == home.bridgeID)
    }

    @Test func staysWhenNothingLocalAnswers() {
        #expect(PlaceChoice.switchTarget(from: office, home: home, extras: [office], found: []) == nil)
    }

    @Test func staysOnTheCurrentBridge() {
        var here = office
        here.host = "office.example.com"
        let target = PlaceChoice.switchTarget(from: here, home: home, extras: [office], found: [
            found("001788fffe000002", at: "office.example.com"),
        ])
        #expect(target == nil)
    }

    @Test func looksWhileConnectedOnlyWithOtherPlaces() {
        #expect(PlaceChoice.shouldLook(isOffline: false, hasOtherPlaces: true))
        #expect(!PlaceChoice.shouldLook(isOffline: false, hasOtherPlaces: false))
        #expect(PlaceChoice.shouldLook(isOffline: true, hasOtherPlaces: false))
    }
}

@Suite struct DiscoveryAddressTests {
    @Test func dropsTheInterfaceScope() throws {
        let scoped = try #require(IPv4Address("192.168.1.20%en0"))
        #expect(BridgeDiscovery.dottedQuad(scoped) == "192.168.1.20")
    }
}
