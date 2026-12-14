import Foundation

/// 1-bit conversion (DESIGN.md §8). Art regions use **error-diffusion dithering** (Atkinson / Floyd–
/// Steinberg) for tone; text/line-art regions use a **hard threshold** so they stay crisp — never dithered.
/// All deterministic → golden-testable.
public enum Dither {

    /// Hard threshold: pixels darker than `level` become black. Used for text and mana symbols.
    public static func threshold(_ gray: Grayscale, level: UInt8 = 128) -> Bitmap1 {
        var out = Bitmap1(width: gray.width, height: gray.height)
        for y in 0..<gray.height {
            for x in 0..<gray.width where gray.at(x, y) < level {
                out.set(x, y, true)
            }
        }
        return out
    }

    /// Atkinson dithering — the classic, high-contrast Mac dither (light, good for thermal art).
    public static func atkinson(_ gray: Grayscale) -> Bitmap1 {
        diffuse(gray, divisor: 8, taps: [
            (1, 0, 1), (2, 0, 1),
            (-1, 1, 1), (0, 1, 1), (1, 1, 1),
            (0, 2, 1),
        ])
    }

    /// Floyd–Steinberg dithering.
    public static func floydSteinberg(_ gray: Grayscale) -> Bitmap1 {
        diffuse(gray, divisor: 16, taps: [
            (1, 0, 7),
            (-1, 1, 3), (0, 1, 5), (1, 1, 1),
        ])
    }

    /// Generic error diffusion. `taps` are (dx, dy, weight); error spread = weight/divisor.
    private static func diffuse(_ gray: Grayscale, divisor: Int, taps: [(Int, Int, Int)]) -> Bitmap1 {
        let w = gray.width, h = gray.height
        guard w > 0, h > 0 else { return Bitmap1(width: w, height: h) }
        var buf = gray.pixels.map { Int($0) }
        var out = Bitmap1(width: w, height: h)
        for y in 0..<h {
            for x in 0..<w {
                let old = buf[y * w + x]
                let new = old < 128 ? 0 : 255
                if new == 0 { out.set(x, y, true) }
                let error = old - new
                for (dx, dy, weight) in taps {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                    buf[ny * w + nx] += error * weight / divisor
                }
            }
        }
        return out
    }
}
