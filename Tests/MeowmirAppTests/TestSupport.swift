import Foundation
import GRDB
import XCTest
@testable import CardDB
@testable import GameEngine
@testable import Printer
@testable import MeowmirApp

enum AppFixture {
    static func card(_ id: String, _ name: String, mv: Int, types: String, colors: String = "",
                     isLand: Bool = false, isBasic: Bool = false, rng: Bool = true) -> Card {
        Card(oracleID: id, scryfallID: "s", name: name, manaValue: mv, manaCost: "", typeLine: "Type",
             cardTypes: types, oracleText: "Text.", power: types.contains("creature") ? "1" : nil,
             toughness: types.contains("creature") ? "1" : nil, loyalty: nil, colors: colors,
             colorIdentity: colors, rarity: "common", legalities: "{}", layout: "normal",
             artCropURI: nil, imageURI: nil, isLand: isLand, isBasicLand: isBasic, isToken: false,
             rngEligible: rng, banned: false)
    }

    /// A transform DFC with per-face image URIs (MV 5 so it doesn't affect the MV-1 creature counts).
    static func werewolf() -> Card {
        Card(oracleID: "wolf", scryfallID: "s", name: "Werewolf // Predator", manaValue: 5, manaCost: "",
             typeLine: "Creature", cardTypes: "creature", oracleText: "", power: "2", toughness: "2",
             loyalty: nil, colors: "R", colorIdentity: "R", rarity: "rare", legalities: "{}",
             layout: "transform", artCropURI: "front-art", imageURI: "front-img",
             isLand: false, isBasicLand: false, isToken: false, rngEligible: true, banned: false)
    }
    static func werewolfFaces() -> [CardFace] {
        [CardFace(oracleID: "wolf", faceIndex: 0, name: "Werewolf", manaCost: "{R}", typeLine: "Creature",
                  cardTypes: "creature", oracleText: "", power: "2", toughness: "2", loyalty: nil,
                  artCropURI: "front-art", imageURI: "front-img"),
         CardFace(oracleID: "wolf", faceIndex: 1, name: "Predator", manaCost: "", typeLine: "Creature",
                  cardTypes: "creature", oracleText: "", power: "4", toughness: "4", loyalty: nil,
                  artCropURI: "back-art", imageURI: "back-img")]
    }

    static func database(_ test: XCTestCase) throws -> CardDatabase {
        let cards = [
            card("c1", "Bear One", mv: 1, types: "creature", colors: "G"),
            card("c2", "Bear Two", mv: 1, types: "creature", colors: "G"),
            card("bolt", "Lightning Bolt", mv: 1, types: "instant", colors: "R"),
            card("tower", "Command Tower", mv: 0, types: "land", isLand: true),
            card("forest", "Forest", mv: 0, types: "land", isLand: true, isBasic: true),
            werewolf(),
        ]
        let path = NSTemporaryDirectory() + "app-\(UUID().uuidString).sqlite"
        let q = try DatabaseQueue(path: path)
        try q.write { db in
            try CardSchema.migrate(db)
            for c in cards {
                try c.insert(db)
                for t in c.typeSet {
                    try db.execute(sql: "INSERT OR IGNORE INTO card_type_map (oracle_id,card_type) VALUES (?,?)",
                                   arguments: [c.oracleID, t])
                }
            }
            for f in werewolfFaces() { try f.insert(db) }
        }
        test.addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return try CardDatabase(path: path)
    }
}

/// Records which image URIs the reveal asks for (no network).
final class RecordingArtProvider: ArtProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var _uris: [String] = []
    var requestedURIs: [String] { lock.withLock { _uris } }
    func art(for card: Card, faceIndex: Int, kind: ArtKind) async -> CGImageBox? {
        if let uri = (kind == .artCrop ? card.artCropURI : card.imageURI) {
            lock.withLock { _uris.append(uri) }
        }
        return nil
    }
    func image(uri: String, cacheKey: String) async -> CGImageBox? {
        lock.withLock { _uris.append(uri) }
        return nil
    }
}

/// In-memory preset store (avoids polluting UserDefaults in tests).
final class PresetBox { var data: Data? }
func memoryPresetStore(_ box: PresetBox) -> PresetStore {
    PresetStore(load: { box.data }, save: { box.data = $0 })
}

#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// A tiny valid PNG for art-cache tests.
func tinyPNG() -> Data {
    let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    let image = ctx.makeImage()!
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}
#endif

/// Capturing BLE mock for the print-flow assertions.
final class AppMockTransport: PrinterTransport, @unchecked Sendable {
    var isConnected = true
    var maxWriteLength = 180
    var onNotification: (@Sendable ([UInt8]) -> Void)?
    private(set) var written = Data()
    func connect() async throws { isConnected = true }
    func disconnect() { isConnected = false }
    func write(_ data: Data) async throws { written.append(data) }
}
