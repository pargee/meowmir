import Foundation

/// A 1-bit-per-pixel bitmap (DESIGN.md §8): `true` = black (ink). Rows are byte-packed MSB-first at the
/// rendering layer; the printer transport applies its own bit-reversal quirk (§7), so that lives in Printer.
public struct Bitmap1: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// One bit per pixel, row-major, MSB-first. `bytesPerRow = ceil(width/8)`.
    public private(set) var bytes: [UInt8]

    public var bytesPerRow: Int { (width + 7) / 8 }

    public init(width: Int, height: Int) {
        self.width = max(0, width)
        self.height = max(0, height)
        self.bytes = [UInt8](repeating: 0, count: ((max(0, width) + 7) / 8) * max(0, height))
    }

    public init(width: Int, height: Int, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    @inline(__always) private func index(_ x: Int, _ y: Int) -> (Int, UInt8) {
        let byte = y * bytesPerRow + (x >> 3)
        let mask = UInt8(0x80) >> UInt8(x & 7)
        return (byte, mask)
    }

    public func pixel(_ x: Int, _ y: Int) -> Bool {
        guard x >= 0, x < width, y >= 0, y < height else { return false }
        let (b, mask) = index(x, y)
        return bytes[b] & mask != 0
    }

    public mutating func set(_ x: Int, _ y: Int, _ on: Bool) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        let (b, mask) = index(x, y)
        if on { bytes[b] |= mask } else { bytes[b] &= ~mask }
    }

    /// Count of black pixels — handy for tests asserting "has ink" / dither density.
    public var blackCount: Int {
        var n = 0
        for y in 0..<height { for x in 0..<width where pixel(x, y) { n += 1 } }
        return n
    }

    /// Blit another bitmap at (ox, oy).
    public mutating func draw(_ other: Bitmap1, at ox: Int, _ oy: Int) {
        for y in 0..<other.height {
            for x in 0..<other.width where other.pixel(x, y) {
                set(ox + x, oy + y, true)
            }
        }
    }

    /// A 180°-rotated copy (the DFC fold-mode back face, §8).
    public func rotated180() -> Bitmap1 {
        var out = Bitmap1(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width where pixel(x, y) {
                out.set(width - 1 - x, height - 1 - y, true)
            }
        }
        return out
    }

    /// Crop a sub-rectangle (clamped).
    public func crop(x: Int, y: Int, width cw: Int, height ch: Int) -> Bitmap1 {
        var out = Bitmap1(width: cw, height: ch)
        for j in 0..<ch {
            for i in 0..<cw where pixel(x + i, y + j) {
                out.set(i, j, true)
            }
        }
        return out
    }
}

#if canImport(CoreGraphics)
import CoreGraphics

extension Bitmap1 {
    /// Rasterize this 1-bit thermal bitmap into an RGBA `CGImage` for on-screen print preview and sharing.
    /// Defaults to deep carbon ink on warm thermal-paper stock so the preview reads like a real 57mm slip.
    public func toCGImage(
        ink: (UInt8, UInt8, UInt8) = (0x14, 0x14, 0x18),
        paper: (UInt8, UInt8, UInt8) = (0xFA, 0xF9, 0xF4)
    ) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        var rgba = [UInt8](repeating: 0xFF, count: width * height * 4)
        for y in 0..<height {
            let rowOffset = y * width * 4
            for x in 0..<width {
                let c = pixel(x, y) ? ink : paper
                let idx = rowOffset + x * 4
                rgba[idx] = c.0
                rgba[idx + 1] = c.1
                rgba[idx + 2] = c.2
                rgba[idx + 3] = 0xFF
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}
#endif
