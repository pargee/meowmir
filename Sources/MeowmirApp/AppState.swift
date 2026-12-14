import Foundation
import CardDB
import GameEngine
import Rendering
import Printer

/// Printer connection + print settings + the per-roll print intent (DESIGN.md §8/§16).
public struct PrinterState: Sendable, Equatable {
    public var isConnected: Bool
    public var modelName: String?
    public var settings: PrintSettings
    public var renderOptions: RenderOptions
    /// "Print + reveal" vs "Screen only" — defaults to print when connected.
    public var printIntent: Bool
    public var autoPrintInstantsSorceries: Bool
    public var lastWarnings: [PrinterWarning]
    public var lastPrintError: String?

    public init(
        isConnected: Bool = false, modelName: String? = nil, settings: PrintSettings = .default,
        renderOptions: RenderOptions = .default, printIntent: Bool = true,
        autoPrintInstantsSorceries: Bool = false, lastWarnings: [PrinterWarning] = [],
        lastPrintError: String? = nil
    ) {
        self.isConnected = isConnected; self.modelName = modelName; self.settings = settings
        self.renderOptions = renderOptions; self.printIntent = printIntent
        self.autoPrintInstantsSorceries = autoPrintInstantsSorceries
        self.lastWarnings = lastWarnings; self.lastPrintError = lastPrintError
    }

    /// Whether a generated card should auto-print (DESIGN.md §8): connected + intent, and — for
    /// instants/sorceries — only when the opt-in toggle is on. Manual print is always available separately.
    public func shouldAutoPrint(annotation: Annotation) -> Bool {
        guard isConnected, printIntent else { return false }
        if annotation == .castCopy { return autoPrintInstantsSorceries }
        return true
    }

    /// The status-chip label (§8).
    public var statusLabel: String { isConnected ? "\(modelName ?? "Printer") connected" : "Screen only" }
    /// SF Symbol paired with the label in the status chip — a display when screen-only, a printer when connected.
    public var statusIcon: String { isConnected ? "printer.fill" : "iphone" }
}

/// DB version / update status (DESIGN.md §9 Data).
public struct DataState: Sendable, Equatable {
    public var dbVersion: Int
    public var cardCount: Int
    public var updateStatus: String?

    /// Set by the cheap launch check when Scryfall has rebuilt its export since ours was built. Drives the
    /// badge on the Settings tab; the download itself only happens if the player asks for it.
    public var updateAvailable: Bool = false
    /// Progress of an in-flight rebuild, `nil` when none is running.
    public var refreshProgress: CardDataSync.Progress?
    public var refreshError: String?

    public init(dbVersion: Int = 0, cardCount: Int = 0, updateStatus: String? = nil) {
        self.dbVersion = dbVersion; self.cardCount = cardCount; self.updateStatus = updateStatus
    }

    public var isRefreshing: Bool { refreshProgress != nil }
}

/// Which image a request wants (DESIGN.md §3): the cropped art for the dithered print, or the full card for
/// the on-screen reveal.
public enum ArtKind: String, Sendable { case artCrop, full }

/// Supplies card art for the reveal/print (DESIGN.md §3). The default returns nil → text-only print +
/// placeholder reveal (the documented offline fallback).
public protocol ArtProvider: Sendable {
    func art(for card: Card, faceIndex: Int, kind: ArtKind) async -> CGImageBox?
    /// Fetch-and-cache an arbitrary image URI (e.g. a DFC back face's own `image_uri`).
    func image(uri: String, cacheKey: String) async -> CGImageBox?
}

/// Sendable wrapper so an art image can cross actor boundaries.
public struct CGImageBox: @unchecked Sendable {
    #if canImport(CoreGraphics)
    public let image: CGImage
    public init(_ image: CGImage) { self.image = image }
    #endif
}

public struct NullArtProvider: ArtProvider {
    public init() {}
    public func art(for card: Card, faceIndex: Int, kind: ArtKind) async -> CGImageBox? { nil }
    public func image(uri: String, cacheKey: String) async -> CGImageBox? { nil }
}

#if canImport(CoreGraphics)
import CoreGraphics
#endif
