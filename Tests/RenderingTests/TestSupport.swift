import Foundation
import XCTest
@testable import CardDB
@testable import Rendering

#if canImport(CoreGraphics)
import CoreGraphics
#endif

enum TestCards {
    static func card(
        oracleID: String = "c", name: String, manaCost: String = "", typeLine: String = "",
        oracleText: String = "", power: String? = nil, toughness: String? = nil, loyalty: String? = nil,
        layout: String = "normal", hasArt: Bool = true
    ) -> Card {
        Card(oracleID: oracleID, scryfallID: "s", name: name, manaValue: 0, manaCost: manaCost,
             typeLine: typeLine, cardTypes: "", oracleText: oracleText, power: power, toughness: toughness,
             loyalty: loyalty, colors: "", colorIdentity: "", rarity: "common", legalities: "{}",
             layout: layout, artCropURI: hasArt ? "art" : nil, imageURI: hasArt ? "img" : nil,
             isLand: false, isBasicLand: false, isToken: false, rngEligible: true, banned: false)
    }

    static func face(_ idx: Int, _ name: String, cost: String = "", type: String = "",
                     text: String = "", power: String? = nil, toughness: String? = nil) -> CardFace {
        CardFace(oracleID: "c", faceIndex: idx, name: name, manaCost: cost, typeLine: type,
                 cardTypes: "", oracleText: text, power: power, toughness: toughness, loyalty: nil,
                 artCropURI: "art", imageURI: "img")
    }
}

#if canImport(CoreGraphics)
enum TestArt {
    /// A deterministic left→right grayscale gradient CGImage for dither/render tests.
    static func gradient(width: Int = 64, height: Int = 32) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: width * height)
        for y in 0..<height { for x in 0..<width { p[y * width + x] = UInt8(x * 255 / max(1, width - 1)) } }
        return ctx.makeImage()!
    }

    static func gradientGray(width: Int, height: Int) -> Grayscale {
        var g = Grayscale(width: width, height: height)
        for y in 0..<height { for x in 0..<width { g.set(x, y, UInt8(x * 255 / max(1, width - 1))) } }
        return g
    }
}
#endif

/// Committed golden-image / golden-geometry helper. On first run it writes the golden next to the tests and
/// fails (asking for a re-run); thereafter it compares. PBM/txt goldens are deterministic and machine-
/// independent (the geometry goldens use the fixed-advance MonospaceMeasurer).
enum Golden {
    static func dir(_ file: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(file)").deletingLastPathComponent().appendingPathComponent("Goldens")
    }

    static func assertBitmap(_ bitmap: Bitmap1, _ name: String, file: StaticString = #filePath,
                             line: UInt = #line) {
        let url = dir().appendingPathComponent("\(name).pbm")
        ensureDir()
        guard FileManager.default.fileExists(atPath: url.path) else {
            try? PBM.encode(bitmap).write(to: url)
            return XCTFail("generated golden \(name).pbm — re-run to compare", file: file, line: line)
        }
        guard let data = try? Data(contentsOf: url), let golden = try? PBM.decode(data) else {
            return XCTFail("could not read golden \(name).pbm", file: file, line: line)
        }
        XCTAssertEqual(bitmap, golden, "golden image mismatch: \(name)", file: file, line: line)
    }

    static func assertText(_ text: String, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let url = dir().appendingPathComponent("\(name).txt")
        ensureDir()
        guard FileManager.default.fileExists(atPath: url.path) else {
            try? Data(text.utf8).write(to: url)
            return XCTFail("generated golden \(name).txt — re-run to compare", file: file, line: line)
        }
        let golden = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        XCTAssertEqual(text, golden, "golden geometry mismatch: \(name)", file: file, line: line)
    }

    private static func ensureDir() {
        try? FileManager.default.createDirectory(at: dir(), withIntermediateDirectories: true)
    }
}
