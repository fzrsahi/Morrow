import SwiftUI
import AppKit
import MorrowCore

/// Basketball mini-game ("Notch Hoops") for the expanded notch `.game` tab.
/// The court scene is a setting; its art is 16-bit in the Pixel theme and smooth in the Modern theme.
/// Zero idle cost: mounted only when `.game` is active, and only runs `TimelineView`
/// while `engine.needsTick && animationGate.animationsActive` is true.
struct NotchHoopsView: View {
    var appState: AppState

    @AppStorage(SettingsKey.notchHoopsHighScore) private var storedHighScore = SettingsDefaults.notchHoopsHighScore
    @AppStorage(SettingsKey.notchHoopsPositionMode) private var storedPositionMode = SettingsDefaults.notchHoopsPositionMode
    @AppStorage(SettingsKey.hapticOnHover) private var hapticOnHover = SettingsDefaults.hapticOnHover
    @AppStorage(SettingsKey.islandUITheme) private var islandUITheme = SettingsDefaults.islandUITheme
    @AppStorage(SettingsKey.notchHoopsCourt) private var courtRaw = SettingsDefaults.notchHoopsCourt
    @ObservedObject private var animationGate = MascotAnimationGate.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var engine: NotchHoopsEngine
    @State private var dragTranslation: CGSize?
    @State private var lastTickDate: Date?

    init(
        appState: AppState,
        initialEngine: NotchHoopsEngine = NotchHoopsEngine(),
        initialDrag: CGSize? = nil
    ) {
        self.appState = appState
        _engine = State(initialValue: initialEngine)
        _dragTranslation = State(initialValue: initialDrag)
    }

    private var isPixel: Bool {
        islandUITheme != IslandUITheme.modern.rawValue
    }

    private var scene: HoopsCourtScene {
        HoopsCourtScene(rawValue: courtRaw) ?? .gym
    }

    private var style: HoopsStyle {
        HoopsStyle(scene: scene, isPixel: isPixel)
    }

    private var isAnimating: Bool {
        // Gate only on panel visibility & wake state — never on mascot's musicPlaying suppression,
        // otherwise throwing the ball while music is playing freezes physics in .flying.
        engine.needsTick && animationGate.state.isVisible && animationGate.state.isAwake
    }

    var body: some View {
        interactiveCourt
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .onAppear {
            engine.highScore = max(engine.highScore, storedHighScore)
            if let mode = NotchHoopsEngine.PositionMode(rawValue: storedPositionMode),
               engine.positionMode != mode {
                engine.positionMode = mode
            }
            lastTickDate = nil
        }
        .onDisappear {
            appState.isGameInteractionLocked = false
            lastTickDate = nil
        }
        .onChange(of: engine.highScore) { _, newValue in
            if newValue > storedHighScore {
                storedHighScore = newValue
            }
        }
        .onChange(of: storedHighScore) { _, newValue in
            if newValue == 0 {
                engine.highScore = 0
            }
        }
        .onChange(of: storedPositionMode) { _, newValue in
            if let mode = NotchHoopsEngine.PositionMode(rawValue: newValue),
               engine.positionMode != mode {
                engine.positionMode = mode
            }
        }
        .onChange(of: engine.phase) { _, newPhase in
            updateInteractionLock(dragging: dragTranslation != nil, phase: newPhase)
        }
    }

    // MARK: - HUD

    private var scoreboard: some View {
        VStack(alignment: .leading, spacing: 5) {
            Group {
                if isPixel {
                    HStack(alignment: .top, spacing: 14) {
                        pixelStat("SCORE", value: String(format: "%02d", engine.score), color: style.accent)
                        pixelStat("BEST", value: String(format: "%02d", engine.highScore), color: .white)
                        VStack(alignment: .leading, spacing: 4) {
                            PixelText(text: "BALLS", color: style.label, pixelSize: 1.3)
                            ballsIndicator
                        }
                    }
                    .padding(8)
                    .background(style.panel)
                    .overlay(Rectangle().stroke(style.edge, lineWidth: 1.5))
                } else {
                    HStack(alignment: .bottom, spacing: 14) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Score").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(style.label)
                            Text("\(engine.score)")
                                .font(.system(size: 27, weight: .heavy))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .contentTransition(.numericText())
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            ballsIndicator
                            Text("Best \(engine.highScore)")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(style.label)
                        }
                        .padding(.bottom, 4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(style.panel))
                }
            }

            if engine.streak >= 2 {
                if isPixel {
                    PixelText(text: "STREAK \(engine.streak)", color: style.accent, pixelSize: 1.3)
                } else {
                    Text("Streak \(engine.streak)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(HoopsPalette.modernOrangeLight)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }

    private func pixelStat(_ title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PixelText(text: title, color: style.label, pixelSize: 1.3)
            PixelText(text: value, color: color, pixelSize: 1.3)
        }
    }

    private var ballsIndicator: some View {
        HStack(spacing: 4) {
            ForEach(0..<NotchHoopsEngine.maxBalls, id: \.self) { index in
                let active = index < engine.ballsRemaining
                let color = isPixel ? HoopsPalette.pixelOrange : HoopsPalette.modernOrange
                RoundedRectangle(cornerRadius: isPixel ? 0 : 4)
                    .fill(active ? color : Color.white.opacity(0.14))
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(engine.ballsRemaining) misses left")
    }

    private var positionFilterBar: some View {
        HStack(spacing: 2) {
            ForEach(NotchHoopsEngine.PositionMode.allCases, id: \.self) { mode in
                let selected = engine.positionMode == mode
                Button {
                    engine.positionMode = mode
                    storedPositionMode = mode.rawValue
                } label: {
                    segmentLabel(Self.title(for: mode), selected: selected)
                }
                .buttonStyle(.plain)
                .help(mode == .random ? "Shoot from a random spot" : "Shoot from the \(mode.points) point spot")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            Button {
                resetRound()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(style.label)
                    .frame(width: 24, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Reset game")
            .accessibilityLabel("Reset game")
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: isPixel ? 0 : 8, style: .continuous)
                .fill(style.panel)
        )
        .overlay {
            if isPixel {
                Rectangle().stroke(style.edge, lineWidth: 1.5)
            }
        }
    }

    private func segmentLabel(_ title: String, selected: Bool) -> some View {
        Group {
            if isPixel {
                PixelText(
                    text: title,
                    color: selected ? style.accentInk : style.label,
                    pixelSize: 1.25
                )
            } else {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(selected ? HoopsPalette.modernInk : HoopsPalette.secondary)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(
            RoundedRectangle(cornerRadius: isPixel ? 0 : 5, style: .continuous)
                .fill(selected ? style.selected : Color.clear)
        )
        .contentShape(Rectangle())
    }

    private static func title(for mode: NotchHoopsEngine.PositionMode) -> String {
        mode == .random ? "Random" : "\(mode.points) pt"
    }

    // MARK: - Game Over

    private var gameOverOverlay: some View {
        ZStack {
            (isPixel ? HoopsPalette.pixelScrim : HoopsPalette.modernScrim)

            VStack(spacing: 8) {
                if isPixel {
                    PixelText(text: "OUT OF BALLS", color: HoopsPalette.pixelTitle, pixelSize: 3)
                    PixelText(
                        text: "SCORE \(String(format: "%02d", engine.score)) • BEST \(String(format: "%02d", engine.highScore))",
                        color: .white,
                        pixelSize: 1.5
                    )
                } else {
                    Text("Out of balls")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("You scored \(engine.score). Your best is \(engine.highScore).")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.75))
                }

                Button {
                    resetRound()
                } label: {
                    Group {
                        if isPixel {
                            PixelText(text: "PLAY AGAIN", color: style.accentInk, pixelSize: 1.6)
                        } else {
                            Text("Play again")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HoopsPalette.modernInk)
                        }
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: isPixel ? 0 : 7, style: .continuous)
                            .fill(style.selected)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play again")
                .padding(.top, 6)
            }
        }
    }

    // MARK: - Interactive Court

    private var interactiveCourt: some View {
        ZStack {
            // Drawn outside the TimelineView, which only advances the physics.
            NotchHoopsCourt(engine: engine, drag: dragTranslation, style: style)

            TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 30.0 : nil, paused: !isAnimating)) { timeline in
                Color.clear
                    .onChange(of: timeline.date) { oldDate, newDate in
                        guard isAnimating else { return }
                        let previous = lastTickDate ?? oldDate
                        let dt = newDate.timeIntervalSince(previous)
                        lastTickDate = newDate
                        engine.step(dt: dt)
                        flushSoundEvents()
                        if !engine.needsTick {
                            lastTickDate = nil
                            updateInteractionLock(dragging: dragTranslation != nil, phase: engine.phase)
                        }
                    }
            }
            .onChange(of: isAnimating) { _, active in
                if !active { lastTickDate = nil }
            }

            CourtGestureOverlay(
                isEnabled: engine.phase == .ready,
                onDragChanged: { translation in
                    guard engine.phase == .ready else { return }
                    dragTranslation = translation
                    updateInteractionLock(dragging: true, phase: engine.phase)
                },
                onDragEnded: { translation in
                    dragTranslation = nil
                    guard engine.phase == .ready else {
                        updateInteractionLock(dragging: false, phase: engine.phase)
                        return
                    }
                    lastTickDate = Date()
                    let launched = engine.launch(
                        dragDeltaX: Double(translation.width),
                        dragDeltaY: Double(translation.height)
                    )
                    if launched && hapticOnHover {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                    }
                    flushSoundEvents()
                    updateInteractionLock(dragging: false, phase: engine.phase)
                }
            )

            VStack {
                HStack(alignment: .top) {
                    scoreboard
                    Spacer()
                    positionFilterBar
                }
                Spacer()
            }
            .padding(8)

            if engine.phase == .gameOver {
                gameOverOverlay
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: engine.phase == .gameOver)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: engine.score)
        .frame(height: 250)
        .contentShape(Rectangle())
    }

    private func resetRound() {
        engine.resetGame()
        dragTranslation = nil
        lastTickDate = nil
    }

    private func updateInteractionLock(dragging: Bool, phase: NotchHoopsEngine.Phase) {
        let locked = dragging || phase == .flying
        if appState.isGameInteractionLocked != locked {
            appState.isGameInteractionLocked = locked
        }
    }

    private func flushSoundEvents() {
        for event in engine.drainSoundEvents() {
            NotchHoopsSoundPlayer.shared.play(event)
        }
    }
}

/// AppKit mouse-drag overlay so court swipes work reliably on the first click/drag inside the nonactivating notch panel.
struct CourtGestureOverlay: NSViewRepresentable {
    var isEnabled: Bool
    var onDragChanged: (CGSize) -> Void
    var onDragEnded: (CGSize) -> Void

    func makeNSView(context: Context) -> DragTrackingNSView {
        let view = DragTrackingNSView()
        view.isEnabled = isEnabled
        view.onDragChanged = onDragChanged
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: DragTrackingNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onDragChanged = onDragChanged
        nsView.onDragEnded = onDragEnded
    }

    final class DragTrackingNSView: NSView {
        var isEnabled: Bool = true
        var onDragChanged: ((CGSize) -> Void)?
        var onDragEnded: ((CGSize) -> Void)?
        private var dragStart: NSPoint?

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard isEnabled, bounds.contains(point) else { return nil }
            return self
        }

        override func mouseDown(with event: NSEvent) {
            guard isEnabled else {
                super.mouseDown(with: event)
                return
            }
            window?.makeKey()
            dragStart = convert(event.locationInWindow, from: nil)
        }

        override func mouseDragged(with event: NSEvent) {
            guard isEnabled, let start = dragStart else { return }
            let current = convert(event.locationInWindow, from: nil)
            let delta = CGSize(width: current.x - start.x, height: current.y - start.y)
            guard hypot(delta.width, delta.height) >= 4 else { return }
            onDragChanged?(delta)
        }

        override func mouseUp(with event: NSEvent) {
            guard let start = dragStart else { return }
            dragStart = nil
            let current = convert(event.locationInWindow, from: nil)
            let delta = CGSize(width: current.x - start.x, height: current.y - start.y)
            onDragEnded?(delta)
        }
    }
}
