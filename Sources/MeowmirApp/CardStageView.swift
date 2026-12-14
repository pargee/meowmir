#if canImport(SwiftUI)
import SwiftUI
import CoreGraphics
import CardDB
import GameEngine
import Rendering

/// The full-screen card moment (DESIGN.md §8/§16): rolling → faceDown → revealed.
///
/// Uses our original IP-clean geometric Meowmir card back during the roll and face-down state, runs thermal
/// printing in parallel with a live hardware feed bar, reveals on a deliberate manual tap via a true 3D
/// turn-over, and offers Flip, live 1-bit Thermal Slip preview, Print, Scryfall Rulings, and Table QR.
@available(iOS 17, macOS 14, *)
struct CardStageView: View {
    @Bindable var model: AppModel
    @Bindable var stage: CardStageModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var faceImages: [Int: CGImage] = [:]
    @State private var slipImage: CGImage?
    @State private var showingSlip = false
    @State private var showRulings = false
    @State private var showQR = false
    @State private var bounce: CGFloat = 1
    @State private var reelOffset: CGFloat = 420
    @State private var showPrintedConfirmation = false

    /// MTG card proportions (63 × 88 mm).
    private static let cardAspect: CGFloat = 0.716

    /// Real MTG corner radius (~1/19 of width) trims Scryfall JPEG white corners consistently.
    static func cornerRadius(width: CGFloat) -> CGFloat { width * 0.052 }

    private var displayedSide: CardSide { stage.phase == .revealed ? stage.shownSide : .cardBack }

    private var isTransformDFC: Bool {
        stage.result.card.layout == "transform" || stage.result.card.layout == "modal_dfc"
    }

    var body: some View {
        ZStack {
            // Frosted dark surround — cards are photographic art and read cleanest over a deep backdrop in
            // both light and dark modes (DESIGN.md §8).
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.68)
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                if stage.phase == .rolling {
                    stage.skipRoll()
                } else if stage.phase == .revealed {
                    close()
                }
            }

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                Spacer(minLength: 8)

                // Live thermal-printer feed pill (visible while printing or briefly on completion)
                if model.isPrinting || showPrintedConfirmation {
                    thermalFeedBar
                        .padding(.bottom, 12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // Centerpiece: Rolling reel -> 3D FlipCard <-> Thermal Slip preview
                GeometryReader { geo in
                    let size = cardSize(in: geo.size)
                    VStack(spacing: 14) {
                        ZStack {
                            if stage.phase == .rolling {
                                rollingReel(cardSize: size)
                            } else if showingSlip && stage.phase == .revealed {
                                ScrollView(showsIndicators: false) {
                                    ThermalSlipView(image: slipImage, maxWidth: min(size.width - 24, 240))
                                        .padding(.vertical, 12)
                                        .frame(maxWidth: .infinity)
                                }
                                .frame(width: size.width, height: size.height)
                                .background(Color.white.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: 18))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18)
                                        .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                                )
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            } else {
                                cardFrame
                                    .frame(width: size.width, height: size.height)
                            }
                        }

                        caption
                            .frame(height: 22)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }

                Spacer(minLength: 8)

                actionDock
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
            .foregroundStyle(.white)
        }
        .animation(.easeInOut(duration: 0.22), value: model.isPrinting)
        .animation(.easeInOut(duration: 0.22), value: showPrintedConfirmation)
        .animation(.easeInOut(duration: 0.22), value: showingSlip)
        .animation(.easeInOut(duration: 0.22), value: stage.phase)
        .task { await runRollIfNeeded() }
        .task { await loadImage(.face(0)) }
        .task(id: stage.shownSide) { await loadImage(stage.shownSide) }
        .task {
            slipImage = (await model.renderSlipPreview(card: stage.result.card,
                                                       faceIndex: stage.result.faceIndex))?.image
        }
        .onChange(of: model.isPrinting) { wasPrinting, nowPrinting in
            if wasPrinting && !nowPrinting && model.printerState.lastPrintError == nil {
                showPrintedConfirmation = true
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.8))
                    showPrintedConfirmation = false
                }
            }
        }
        .sheet(isPresented: $showRulings) {
            CardRulingsSheet(model: model, card: stage.result.card)
        }
        .sheet(isPresented: $showQR) {
            CardQRSheet(model: model, card: stage.result.card, slipImage: slipImage)
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            if stage.phase == .revealed {
                let isCast = stage.result.annotation == .castCopy
                stagePill(isCast ? "Cast a Copy" : "Token Copy", tinted: isCast)
                stagePill("MV \(stage.result.manaValue)")
                if isTransformDFC {
                    let isBack = stage.shownSide == .face(1)
                    stagePill(isBack ? "Back · 2/2" : "Front · 1/2")
                }
            } else {
                stagePill("Face Down · MV \(stage.result.manaValue)")
            }

            Spacer()

            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.14), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    private func stagePill(_ text: String, tinted: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tinted ? Theme.accent.opacity(0.45) : Color.white.opacity(0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(tinted ? 0.45 : 0.16), lineWidth: 1))
    }

    // MARK: - Live Thermal Feed Pill

    private var thermalFeedBar: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(Theme.printerGreen)
                .frame(width: 7, height: 7)
            Text(model.isPrinting
                 ? "Printing on \(model.printerState.modelName ?? "MX06")…"
                 : "Slip printed · 57mm")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 4)
            if model.isPrinting {
                ProgressView()
                    .tint(Theme.printerGreen)
                    .controlSize(.small)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.printerGreen)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .frame(maxWidth: 288)
        .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
    }

    // MARK: - Rolling Reel (Skippable, Reduce-Motion Aware)

    private func rollingReel(cardSize size: CGSize) -> some View {
        let radius = Self.cornerRadius(width: size.width)
        return HStack(spacing: 16) {
            MeowmirCardBackView(cornerRadius: radius)
                .frame(width: size.width, height: size.height)
                .scaleEffect(0.92)
                .opacity(0.65)
            MeowmirCardBackView(cornerRadius: radius)
                .frame(width: size.width, height: size.height)
                .cardShadow()
            MeowmirCardBackView(cornerRadius: radius)
                .frame(width: size.width, height: size.height)
                .scaleEffect(0.92)
                .opacity(0.65)
        }
        .offset(x: reelOffset)
        .onTapGesture { stage.skipRoll() }
    }

    private func runRollIfNeeded() async {
        guard stage.phase == .rolling else { return }
        if reduceMotion {
            stage.skipRoll()
            return
        }
        reelOffset = 380
        withAnimation(.timingCurve(0.12, 0.85, 0.22, 1.0, duration: stage.rollDuration)) {
            reelOffset = 0
        }
        try? await Task.sleep(for: .seconds(stage.rollDuration))
        if stage.phase == .rolling {
            stage.finishRoll()
        }
    }

    // MARK: - Card Frame & Faces

    private func cardSize(in avail: CGSize) -> CGSize {
        let maxW = max(120, avail.width - 52)
        let maxH = max(160, avail.height - 44)
        let w = min(maxW, maxH * Self.cardAspect)
        return CGSize(width: w, height: w / Self.cardAspect)
    }

    private var cardFrame: some View {
        FlipCard(side: displayedSide, reduceMotion: reduceMotion) { side in
            face(for: side)
        }
        .cardShadow()
        .scaleEffect(bounce)
        .onTapGesture {
            if stage.phase == .revealed {
                model.flip()
            } else {
                stage.skipRoll()
                model.reveal()
            }
            bump()
        }
    }

    @ViewBuilder private func face(for side: CardSide) -> some View {
        switch side {
        case .cardBack:
            GeometryReader { geo in
                MeowmirCardBackView(cornerRadius: Self.cornerRadius(width: geo.size.width))
            }
        case .face(let i):
            if let image = faceImages[i] {
                GeometryReader { geo in
                    let radius = Self.cornerRadius(width: geo.size.width)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: radius))
                        .cardEdge(radius: radius)
                }
            } else {
                cardTextFallback(side: side)
            }
        }
    }

    @ViewBuilder private func cardTextFallback(side: CardSide) -> some View {
        let card = model.faceCard(for: stage, side: side)
        GeometryReader { geo in
            let radius = Self.cornerRadius(width: geo.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(card.name).font(.title3.bold()).foregroundStyle(.white)
                    if !card.manaCost.isEmpty {
                        Text(card.manaCost).font(.subheadline.monospaced()).foregroundStyle(.white.opacity(0.75))
                    }
                    if !card.typeLine.isEmpty {
                        Text(card.typeLine).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                    }
                    Divider().overlay(Color.white.opacity(0.15))
                    ForEach(OracleText.template(card.oracleText, stripReminder: false), id: \.self) {
                        Text($0).font(.callout).foregroundStyle(.white.opacity(0.92))
                    }
                    if let pt = card.powerToughness {
                        HStack {
                            Spacer()
                            Text(pt).font(.headline.bold()).foregroundStyle(.white)
                        }
                        .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
            }
            .background(Color(red: 0x1A / 255, green: 0x1B / 255, blue: 0x23 / 255),
                        in: RoundedRectangle(cornerRadius: radius))
            .cardEdge(radius: radius)
        }
    }

    // MARK: - Caption & Bottom Action Dock

    @ViewBuilder private var caption: some View {
        let text: String = {
            switch stage.phase {
            case .rolling: return "Rolling… tap to skip"
            case .faceDown: return "Tap card to reveal"
            case .revealed:
                if showingSlip { return "384px 1-bit thermal slip preview" }
                if isTransformDFC {
                    return stage.shownSide == .face(1)
                        ? "Showing back face · tap to flip front"
                        : "Tap card to transform · 2-sided"
                }
                return stage.shownSide == .cardBack
                    ? "Face down · tap to turn back over"
                    : "Tap card to flip face-down"
            }
        }()

        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.78))
    }

    @ViewBuilder private var actionDock: some View {
        if stage.phase == .revealed {
            HStack(spacing: 8) {
                dockButton(title: "Flip", icon: "arrow.2.squarepath") {
                    if showingSlip { showingSlip = false }
                    model.flip()
                }

                dockButton(title: "Slip", icon: "receipt", active: showingSlip) {
                    showingSlip.toggle()
                }

                if model.printerState.isConnected {
                    dockButton(title: "Print", icon: "printer", prominent: true) {
                        model.printCurrentCard()
                    }
                }

                dockButton(title: "Rulings", icon: "text.book.closed") {
                    showRulings = true
                }

                dockButton(icon: "qrcode", accessibilityLabel: "Share QR and slip") {
                    showQR = true
                }
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private func dockButton(
        title: String? = nil,
        icon: String,
        prominent: Bool = false,
        active: Bool = false,
        accessibilityLabel: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                if let title {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(active ? Color.black : Color.white)
            .padding(.horizontal, title == nil ? 12 : 12)
            .frame(height: 44)
            .background(
                active ? Color.white : (prominent ? Theme.accent : Color.white.opacity(0.13)),
                in: RoundedRectangle(cornerRadius: 13)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(active || prominent ? Color.clear : Color.white.opacity(0.18), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel ?? title ?? icon)
    }

    // MARK: - Actions

    private func close() { model.closeStage() }

    private func bump() {
        guard !reduceMotion else { return }
        bounce = 0.96
        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { bounce = 1 }
    }

    private func loadImage(_ side: CardSide) async {
        guard case .face(let i) = side, faceImages[i] == nil else { return }
        if let box = await model.faceImage(for: stage, side: side) {
            faceImages[i] = box.image
        }
    }
}

// MARK: - Two-sided flip

/// A perspective card flip. When `side` changes it turns the surface 180° about Y, swapping the visible
/// content at the 90° midpoint so it reads as physically turning the card over. Reduce-motion swaps instantly.
@available(iOS 17, macOS 14, *)
struct FlipCard<Content: View>: View {
    let side: CardSide
    let reduceMotion: Bool
    @ViewBuilder let content: (CardSide) -> Content

    @State private var front: CardSide
    @State private var back: CardSide
    @State private var progress: Double = 0      // 0 → front, 1 → back
    @State private var resetTask: Task<Void, Never>?

    init(side: CardSide, reduceMotion: Bool, @ViewBuilder content: @escaping (CardSide) -> Content) {
        self.side = side
        self.reduceMotion = reduceMotion
        self.content = content
        _front = State(initialValue: side)
        _back = State(initialValue: side)
    }

    var body: some View {
        FlipSurface(progress: progress, front: content(front), back: content(back))
            .onChange(of: side) { _, newSide in turn(to: newSide) }
    }

    private func turn(to newSide: CardSide) {
        guard newSide != front else { return }
        resetTask?.cancel()
        let duration = 0.52
        back = newSide
        progress = 0
        if reduceMotion {
            front = newSide; progress = 0; return
        }
        withAnimation(.easeInOut(duration: duration)) { progress = 1 }
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            front = newSide
            progress = 0
        }
    }
}

@available(iOS 17, macOS 14, *)
struct FlipSurface<Front: View, Back: View>: View, Animatable {
    var progress: Double
    var front: Front
    var back: Back

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let showingFront = progress < 0.5
        ZStack {
            front.opacity(showingFront ? 1 : 0)
            back.opacity(showingFront ? 0 : 1)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .rotation3DEffect(.degrees(progress * 180), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

@available(iOS 17, macOS 14, *)
extension View {
    func cardShadow() -> some View {
        shadow(color: .black.opacity(0.6), radius: 8, x: 0, y: 4)
            .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 16)
    }

    func cardEdge(radius: CGFloat) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
    }
}
#endif
