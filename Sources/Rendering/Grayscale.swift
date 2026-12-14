import Foundation

/// An 8-bit grayscale buffer (0 = black … 255 = white), the intermediate before 1-bit conversion.
public struct Grayscale: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var pixels: [UInt8]   // row-major, 0=black..255=white

    public init(width: Int, height: Int, fill: UInt8 = 255) {
        self.width = max(0, width)
        self.height = max(0, height)
        self.pixels = [UInt8](repeating: fill, count: max(0, width) * max(0, height))
    }

    public init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width; self.height = height; self.pixels = pixels
    }

    public func at(_ x: Int, _ y: Int) -> UInt8 {
        guard x >= 0, x < width, y >= 0, y < height else { return 255 }
        return pixels[y * width + x]
    }

    public mutating func set(_ x: Int, _ y: Int, _ v: UInt8) {
        guard x >= 0, x < width, y >= 0, y < height else { return }
        pixels[y * width + x] = v
    }
}
