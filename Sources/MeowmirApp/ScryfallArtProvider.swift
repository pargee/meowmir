import Foundation
import CardDB
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

/// Fetches card art from Scryfall's CDN **once per card** and caches it on disk (DESIGN.md §3): no
/// re-hotlinking, descriptive User-Agent, offline cache-miss → nil (text-only print / placeholder reveal).
/// The network fetch is injectable so the cache behavior is testable without hitting the network.
public struct ScryfallArtProvider: ArtProvider {
    public static let userAgent = "Meowmir/1.0 (art-cache; +https://github.com/pargee/meowmir)"

    private let cacheDir: URL
    private let fetch: @Sendable (URL) async throws -> Data

    public init(cacheDir: URL, fetch: (@Sendable (URL) async throws -> Data)? = nil) {
        self.cacheDir = cacheDir
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        self.fetch = fetch ?? Self.urlSessionFetch
    }

    public func art(for card: Card, faceIndex: Int, kind: ArtKind) async -> CGImageBox? {
        guard let uri = uri(for: card, kind: kind) else { return nil }
        return await image(uri: uri, cacheKey: "\(card.oracleID)-\(faceIndex)-\(kind.rawValue)")
    }

    /// Fetch-once-and-cache core, keyed by `cacheKey` (safe filename). Offline cache-miss → nil.
    public func image(uri: String, cacheKey: String) async -> CGImageBox? {
        guard let url = URL(string: uri) else { return nil }
        let file = cacheDir.appendingPathComponent(cacheKey.replacingOccurrences(of: "/", with: "_"))

        let data: Data
        if let cached = try? Data(contentsOf: file) {
            data = cached
        } else {
            guard let fetched = try? await fetch(url) else { return nil }
            try? fetched.write(to: file)
            data = fetched
        }
        return decode(data)
    }

    private func uri(for card: Card, kind: ArtKind) -> String? {
        switch kind {
        case .artCrop: return card.artCropURI
        case .full: return card.imageURI
        }
    }

    private func decode(_ data: Data) -> CGImageBox? {
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return CGImageBox(image)
        #else
        return nil
        #endif
    }

    @Sendable private static func urlSessionFetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        return data
    }
}
