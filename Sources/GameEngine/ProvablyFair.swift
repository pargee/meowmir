import Foundation
import CryptoKit

/// Provably-fair RNG seeding (DESIGN.md §5): the per-generation RNG is derived from
/// `hash(serverSeed + clientSeed + nonce)`, and the seeds can be revealed afterward so opponents can
/// verify a pick wasn't rigged. The nonce increments per generation.
public struct ProvablyFair: Sendable, Equatable {
    public var serverSeed: String
    public var clientSeed: String
    public private(set) var nonce: Int

    public init(serverSeed: String, clientSeed: String = "", nonce: Int = 0) {
        self.serverSeed = serverSeed
        self.clientSeed = clientSeed
        self.nonce = nonce
    }

    /// The 64-bit RNG seed for a given nonce: the first 8 bytes of SHA-256(server:client:nonce).
    public static func seed(serverSeed: String, clientSeed: String, nonce: Int) -> UInt64 {
        let digest = SHA256.hash(data: Data("\(serverSeed):\(clientSeed):\(nonce)".utf8))
        var seed: UInt64 = 0
        for byte in digest.prefix(8) { seed = (seed << 8) | UInt64(byte) }
        return seed
    }

    public func seed(forNonce nonce: Int) -> UInt64 {
        Self.seed(serverSeed: serverSeed, clientSeed: clientSeed, nonce: nonce)
    }

    /// A deterministic generator for the current nonce.
    public func generator() -> SeededGenerator { SeededGenerator(seed: seed(forNonce: nonce)) }

    /// Advance to the next generation.
    public mutating func advance() { nonce += 1 }

    /// Human-readable reveal string for the table to verify against.
    public var revealString: String { "server=\(serverSeed) client=\(clientSeed) nonce=\(nonce)" }
}
