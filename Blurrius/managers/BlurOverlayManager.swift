#if os(macOS)
import AppKit
import Combine
import Foundation

private final class GrainPatternLayer: CALayer {
    private let grainImage: CGImage
    private let seed: UInt64

    // < 1.0 macht die Körnung sichtbar feiner.
    var patternScale: CGFloat = 0.5 {
        didSet { setNeedsDisplay() }
    }

    init(grainImage: CGImage, seed: UInt64) {
        self.grainImage = grainImage
        self.seed = seed
        super.init()
        needsDisplayOnBoundsChange = true
        isOpaque = false
        minificationFilter = .nearest
        magnificationFilter = .nearest
    }

    override init(layer: Any) {
        if let layer = layer as? GrainPatternLayer {
            self.grainImage = layer.grainImage
            self.seed = layer.seed
            self.patternScale = layer.patternScale
        } else {
            self.grainImage = NSImage(size: .zero).cgImage(forProposedRect: nil, context: nil, hints: nil) ?? {
                // Fallback wird nie gezeichnet, nur zur Initialisierungspflicht.
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                return CGContext(
                    data: nil,
                    width: 1,
                    height: 1,
                    bitsPerComponent: 8,
                    bytesPerRow: 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )!.makeImage()!
            }()
            self.seed = 0
        }
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func draw(in ctx: CGContext) {
        let scale = max(contentsScale, 1)
        let tileSize = CGSize(
            width: max((CGFloat(grainImage.width) / scale) * patternScale, 1),
            height: max((CGFloat(grainImage.height) / scale) * patternScale, 1)
        )

        // Rotationssicher aufziehen: weniger Tiles als Overlap-Grid, aber weiterhin lückenlos.
        let rotationSafeScale = CGFloat(2.0.squareRoot())
        let strideX = max(tileSize.width, 1)
        let strideY = max(tileSize.height, 1)
        let drawSize = CGSize(
            width: tileSize.width * rotationSafeScale,
            height: tileSize.height * rotationSafeScale
        )

        // Overscan damit rotierte Tiles den gesamten sichtbaren Bereich überdecken.
        let overscan = hypot(drawSize.width, drawSize.height)
        let startX = -overscan
        let endX = bounds.width + overscan
        let startY = -overscan
        let endY = bounds.height + overscan

        ctx.interpolationQuality = .none
        var row = 0
        var y = startY
        while y < endY {
            var column = 0
            var x = startX
            while x < endX {
                let center = CGPoint(x: x + tileSize.width * 0.5, y: y + tileSize.height * 0.5)
                let angle = randomAngle(column: column, row: row)

                ctx.saveGState()
                ctx.translateBy(x: center.x, y: center.y)
                ctx.rotate(by: angle)
                ctx.draw(
                    grainImage,
                    in: CGRect(
                        x: -drawSize.width * 0.5,
                        y: -drawSize.height * 0.5,
                        width: drawSize.width,
                        height: drawSize.height
                    )
                )
                ctx.restoreGState()

                x += strideX
                column += 1
            }
            y += strideY
            row += 1
        }
    }

    private func randomAngle(column: Int, row: Int) -> CGFloat {
        let mixed = mix(seed: seed, x: UInt64(bitPattern: Int64(column)), y: UInt64(bitPattern: Int64(row)))
        let unit = Double(mixed) / Double(UInt64.max)
        return CGFloat(unit * (Double.pi * 2))
    }

    private func mix(seed: UInt64, x: UInt64, y: UInt64) -> UInt64 {
        var value = seed ^ (x &* 0x9E37_79B9_7F4A_7C15) ^ (y &* 0xC2B2_AE3D_27D4_EB4F)
        value ^= value >> 30
        value &*= 0xBF58_476D_1CE4_E5B9
        value ^= value >> 27
        value &*= 0x94D0_49BB_1331_11EB
        value ^= value >> 31
        return value
    }
}

private enum SystemUIBackupKeys {
    static let dock = "systemUI.original.dockAutohide"
    static let menu = "systemUI.original.menuBarAutohide"
    static let hasBackup = "systemUI.original.exists"
}


// MARK: MARK: - BlurOverlayManager


// MARK: MARK: - Type
final class BlurOverlayManager: ObservableObject {

    
    @Published var settingsMenuReloadID = UUID()
    private let grainSeed: UInt64 = .random(in: UInt64.min...UInt64.max)
    
    // MARK: MARK: Published State
    // MARK: MARK: - State Guards
    @Published var isTransitioning = false

    // MARK: MARK: - Configurable
    @Published var blurMaterial: NSVisualEffectView.Material = .appearanceBased {
        didSet {
            updateMaterial()
            UserDefaults.standard.set(blurMaterial.rawValue, forKey: "blurMaterial")
        }
    }
    
    @Published var ignoredApps: [String] = [] {
        didSet {
            // MARK: Änderungen sofort speichern
            UserDefaults.standard.set(ignoredApps, forKey: "ignoredApps")
            // MARK: Overlay ggf. sofort anpassen
            updateFrontmostWindow()
        }
    }
    
    // MARK: - Flashlight Mask
    @Published var isFlashlightEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(isFlashlightEnabled, forKey: "isFlashlightEnabled")
            updateFlashlightMonitoring()
            updateFlashlightVisibility()
            if !isFlashlightEnabled { teardownFlashlight() }
        }
    }

    @Published var flashlightRadius: CGFloat = 120 {
        didSet {
            UserDefaults.standard.set(Double(flashlightRadius), forKey: "flashlightRadius")
            updateFlashlightPath()
            updateFlashlightVisibility()
        }
    }

    private var mouseMoveMonitor: Any?
    private var flashlightMasks: [CGDirectDisplayID: CAShapeLayer] = [:]
    private var flashlightPositions: [CGDirectDisplayID: CGPoint] = [:]

    // Timer-based flashlight polling
    private var flashlightTimer: DispatchSourceTimer?
    private var flashlightIdleTimer: DispatchSourceTimer?
    private var flashlightCurrentPositions: [CGDirectDisplayID: CGPoint] = [:]
    private var flashlightTargetPositions: [CGDirectDisplayID: CGPoint] = [:]
    private var flashlightFPS: Int = 60 { didSet { restartFlashlightTimerIfNeeded() } }
    private var flashlightSmoothing: CGFloat = 0.3 // 0..1, higher = more responsive
    private let flashlightEpsilon: CGFloat = 0.75

    // Throttling and active-screen tracking for flashlight updates
    private var isCoalescingMouse = false
    private let flashlightUpdateInterval: TimeInterval = 1.0 / 60.0 // ~60 FPS
    private var activeFlashlightScreenID: CGDirectDisplayID?
    private var lastDesiredFPS: Int = 60
    private var lastFPSChangeTime: CFTimeInterval = CACurrentMediaTime()
    private let fpsChangeCooldown: CFTimeInterval = 0.2 // 200 ms

    private func updateMaterial() {
        effectViews.values.forEach { $0.material = blurMaterial }
    }

    @Published var blurBlending: NSVisualEffectView.BlendingMode = .behindWindow
    @Published var blurState: NSVisualEffectView.State = .active

    @Published var overlayColor: NSColor = .black.withAlphaComponent(0.001) {
        didSet {
            updateColorLayers()
            if let data = try? NSKeyedArchiver.archivedData(withRootObject: overlayColor, requiringSecureCoding: false) {
                UserDefaults.standard.set(data, forKey: "overlayColor")
            }
        }
    }
    
    @Published var appHidesDock: Bool = false {
        didSet {
            UserDefaults.standard.set(appHidesDock, forKey: "appHidesDock")
            if isEnabled { applySystemUIState() }
        }
    }

    @Published var appHidesMenuBar: Bool = false {
        didSet {
            UserDefaults.standard.set(appHidesMenuBar, forKey: "appHidesMenuBar")
            if isEnabled { applySystemUIState() }
        }
    }


    @Published var grainIntensity: CGFloat = 0 {
        didSet {
            updateGrainLayers()
            UserDefaults.standard.set(Double(grainIntensity), forKey: "grainIntensity")
        }
    }

    @Published var blurStrength: CGFloat = 1 {
        didSet {
            updateBlurStrength()
            UserDefaults.standard.set(Double(blurStrength), forKey: "blurStrength")
        }
    }

    @Published var isEnabled: Bool = false
    

    // MARK: MARK: Internal Storage
    // MARK: MARK: - Internal
    private var overlayWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var effectViews: [CGDirectDisplayID: NSVisualEffectView] = [:]
    private var colorLayers: [CGDirectDisplayID: CALayer] = [:]
    private var grainLayers: [CGDirectDisplayID: CALayer] = [:]

    private var frontmostWindowNumber: Int?
    private var keyWindowTimer: Timer?

    // MARK: MARK: Init / Deinit
    // MARK: MARK: - Init
    init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(rebuildOverlays),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        loadDefaults()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let monitor = mouseMoveMonitor { NSEvent.removeMonitor(monitor) }
        stopFlashlightTimer()
        stopFlashlightIdleChecker()
        keyWindowTimer?.invalidate()
    }

    // MARK: MARK: Enable / Disable
    private let overlayQueue = DispatchQueue(label: "com.mexelrobi.BlurOverlayQueue")

    func enable() {
        backupSystemUIStateIfNeeded()
        overlayQueue.async { [weak self] in
            guard let self = self else { return }
            guard !self.isEnabled else { return }
            DispatchQueue.main.sync {
                self.isTransitioning = true
                // MARK: App-Zustand anwenden
                self.applySystemUIState()
                self.overlayWindows.values.forEach { $0.animations = [:] }
                self.isEnabled = true
                self.createOrUpdateOverlays()
                self.updateOverlays()
                self.updateFlashlightMonitoring()
                self.updateFlashlightVisibility()
                // Ensure flashlight starts offscreen on enable
                for (id, effect) in self.effectViews {
                    if let mask = self.flashlightMasks[id] {
                        let bounds = effect.bounds
                        let offscreenCenter = CGPoint(x: -10_000, y: -10_000)
                        let path = CGMutablePath()
                        path.addRect(bounds)
                        path.addEllipse(in: CGRect(x: offscreenCenter.x - self.flashlightRadius, y: offscreenCenter.y - self.flashlightRadius, width: self.flashlightRadius * 2, height: self.flashlightRadius * 2))
                        mask.path = path
                    }
                }
                self.startKeyWindowPolling()
                self.overlayWindows.values.forEach { window in
                    window.animations = [:]
                    window.alphaValue = 0
                    window.makeKeyAndOrderFront(nil)
                    NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 1
                        window.animator().alphaValue = 1
                    })
                }
                self.isTransitioning = false
            }
        }
    }

    func disable() {
        guard isEnabled else { return }
        isTransitioning = true
        keyWindowTimer?.invalidate()
        keyWindowTimer = nil
        let windows = Array(overlayWindows.values)
        DispatchQueue.main.async {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 1.0
                windows.forEach { $0.animator().alphaValue = 0 }
            }
        }
        // MARK: "Warten" auf anderem Thread
        overlayQueue.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.restoreOriginalSystemUIState()
                windows.forEach { $0.orderOut(nil) }
                self.overlayWindows.removeAll()
                self.effectViews.removeAll()
                self.colorLayers.removeAll()
                self.grainLayers.removeAll()
                self.teardownFlashlight()
                self.isEnabled = false
                self.isTransitioning = false
            }
        }
    }


    // MARK: MARK: Defaults
    private func loadDefaults() {
        let d = UserDefaults.standard
        grainIntensity = CGFloat(d.double(forKey: "grainIntensity"))
        let bs = d.double(forKey: "blurStrength")
        blurStrength = bs == 0 ? 1 : CGFloat(bs)
        
        if let raw = UserDefaults.standard.object(forKey: "blurMaterial") as? Int,
           let material = NSVisualEffectView.Material(rawValue: raw) {
            blurMaterial = material
        }

        appHidesDock = d.bool(forKey: "appHidesDock")
        appHidesMenuBar = d.bool(forKey: "appHidesMenuBar")

        if let data = d.data(forKey: "overlayColor"),
           let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) {
            overlayColor = c
        }
        
        if let savedIgnored = d.array(forKey: "ignoredApps") as? [String] {
            ignoredApps = savedIgnored
        }

        isFlashlightEnabled = d.bool(forKey: "isFlashlightEnabled")
        let fr = d.double(forKey: "flashlightRadius")
        if fr > 0 { flashlightRadius = CGFloat(fr) }
        
    }
    
    private func backupSystemUIStateIfNeeded() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: SystemUIBackupKeys.hasBackup) else { return }
        guard let state = querySystemUIState() else { return }
        d.set(state.dock, forKey: SystemUIBackupKeys.dock)
        d.set(state.menuBar, forKey: SystemUIBackupKeys.menu)
        d.set(true, forKey: SystemUIBackupKeys.hasBackup)
    }

    func restoreOriginalSystemUIState() {
        let d = UserDefaults.standard
        guard d.bool(forKey: SystemUIBackupKeys.hasBackup) else { return }
        let dock = d.bool(forKey: SystemUIBackupKeys.dock)
        let menu = d.bool(forKey: SystemUIBackupKeys.menu)
        setSystemUIState(dock: dock, menuBar: menu)
    }


    // MARK: MARK: System UI
    private func applySystemUIState() {
        setSystemUIState(
            dock: appHidesDock,
            menuBar: appHidesMenuBar
        )
    }

    private func querySystemUIState() -> (dock: Bool, menuBar: Bool)? {
        let script = """
        tell application "System Events"
            tell dock preferences
                return {autohide, autohide menu bar}
            end tell
        end tell
        """

        var error: NSDictionary?
        let appleScript = NSAppleScript(source: script)
        let result = appleScript?.executeAndReturnError(&error)

        if let error {
            print("AppleScript error:", error)
            return nil
        }

        guard let result else { return nil }

        return (
            dock: result.atIndex(1)?.booleanValue ?? false,
            menuBar: result.atIndex(2)?.booleanValue ?? false
        )
    }

    private func setSystemUIState(dock: Bool, menuBar: Bool) {
        let script = """
        tell application "System Events"
            tell dock preferences
                set autohide to \(dock ? "true" : "false")
                set autohide menu bar to \(menuBar ? "true" : "false")
            end tell
        end tell
        """

        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)

        if let error {
            print("AppleScript set error:", error)
        }
    }


    // MARK: MARK: Updates
    func updateOverlays() {
        updateBlurStrength()
        updateColorLayers()
        updateGrainLayers()
        updateFlashlightVisibility()
        updateFlashlightPath()
    }

    private func updateBlurStrength() {
        effectViews.values.forEach { $0.alphaValue = blurStrength }
    }

    private func updateColorLayers() {
        colorLayers.values.forEach { $0.backgroundColor = overlayColor.cgColor }
    }

    private func updateGrainLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, view) in effectViews {
            guard let root = view.layer else { continue }
            if grainIntensity > 0 {
                let layer: CALayer
                if let existing = grainLayers[id] {
                    layer = existing
                } else {
                    guard let new = makeGrainLayer(for: view) else { continue }
                    root.addSublayer(new)
                    grainLayers[id] = new
                    layer = new
                }
                if let grainLayer = layer as? GrainPatternLayer {
                    let scale = backingScale(for: view)
                    if grainLayer.contentsScale != scale {
                        grainLayer.contentsScale = scale
                        grainLayer.setNeedsDisplay()
                    }
                }
                layer.opacity = Float(grainIntensity)
            } else if let existing = grainLayers[id] {
                existing.removeFromSuperlayer()
                grainLayers.removeValue(forKey: id)
            }
        }
        CATransaction.commit()
    }

    // MARK: - Flashlight Handling
    private func updateFlashlightMonitoring() {
        if isFlashlightEnabled {
            startFlashlightIdleChecker()
            checkControlModifierAndUpdateTimer()
        } else {
            stopFlashlightTimer()
            stopFlashlightIdleChecker()
        }
    }

    private func startFlashlightTimer() {
        stopFlashlightTimer()
        guard isEnabled else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.main)
        let interval = DispatchTimeInterval.milliseconds(Int(1000 / max(1, flashlightFPS)))
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            self?.flashlightTick()
        }
        flashlightTimer = timer
        timer.resume()
    }

    private func stopFlashlightTimer() {
        flashlightTimer?.cancel()
        flashlightTimer = nil
    }

    private func restartFlashlightTimerIfNeeded() {
        guard flashlightTimer != nil else { return }
        startFlashlightTimer()
    }

    private func startFlashlightIdleChecker() {
        stopFlashlightIdleChecker()
        guard isEnabled else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            self?.checkControlModifierAndUpdateTimer()
        }
        flashlightIdleTimer = timer
        timer.resume()
    }

    private func stopFlashlightIdleChecker() {
        flashlightIdleTimer?.cancel()
        flashlightIdleTimer = nil
    }

    private func checkControlModifierAndUpdateTimer() {
        let isControlHeld = NSEvent.modifierFlags.contains(.control)
        if isFlashlightEnabled && isControlHeld {
            if flashlightTimer == nil { startFlashlightTimer() }
        } else {
            if flashlightTimer != nil {
                // Gentle deactivate: stop timer and park flashlight offscreen, keep masks/state
                stopFlashlightTimer()
                for (id, effect) in effectViews {
                    parkFlashlightOffscreen(for: id, effect: effect)
                    effect.layer?.mask = nil
                }
            }
        }
    }

    private func stopFlashlightMonitoring() {
        if let monitor = mouseMoveMonitor { NSEvent.removeMonitor(monitor); mouseMoveMonitor = nil }
        stopFlashlightTimer()
        stopFlashlightIdleChecker()
    }

    private func teardownFlashlight() {
        // Remove masks from effect views to fully release masking costs
        for (id, effect) in effectViews {
            if effect.layer?.mask === flashlightMasks[id] {
                effect.layer?.mask = nil
            }
        }
        // Clear all flashlight-related layers and state
        for (_, mask) in flashlightMasks { mask.removeFromSuperlayer() }
        flashlightMasks.removeAll()
        flashlightPositions.removeAll()
        flashlightCurrentPositions.removeAll()
        flashlightTargetPositions.removeAll()
        activeFlashlightScreenID = nil
        // Ensure timers are stopped
        stopFlashlightTimer()
        stopFlashlightIdleChecker()
    }
    
    private func parkFlashlightOffscreen(for id: CGDirectDisplayID, effect: NSVisualEffectView) {
        guard let mask = flashlightMasks[id] else { return }
        let bounds = effect.bounds
        let offscreenCenter = CGPoint(x: -10_000, y: -10_000)
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addEllipse(in: CGRect(x: offscreenCenter.x - flashlightRadius, y: offscreenCenter.y - flashlightRadius, width: flashlightRadius * 2, height: flashlightRadius * 2))
        mask.path = path
    }

    private func flashlightTick() {
        guard isEnabled, isFlashlightEnabled else { return }
        // Removed Control key check and offscreen hiding here - the idle checker manages that now.

        let global = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(global) }) else { return }
        guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
              let effect = effectViews[id], let window = effect.window else { return }

        let previousActive = activeFlashlightScreenID
        activeFlashlightScreenID = id

        // Ensure mask attached when actively tracking
        if let mask = flashlightMasks[id], effect.layer?.mask == nil {
            effect.layer?.mask = mask
        }

        // Convert global -> window -> view
        let windowPoint = window.convertPoint(fromScreen: global)
        let targetLocal = effect.convert(windowPoint, from: nil)
        flashlightTargetPositions[id] = targetLocal

        // Initialize current position if needed
        let current = flashlightCurrentPositions[id] ?? targetLocal
        let newCurrent = CGPoint(
            x: current.x + (targetLocal.x - current.x) * flashlightSmoothing,
            y: current.y + (targetLocal.y - current.y) * flashlightSmoothing
        )
        flashlightCurrentPositions[id] = newCurrent

        // Update only if moved enough
        let lastDrawn = flashlightPositions[id] ?? .zero
        if hypot(newCurrent.x - lastDrawn.x, newCurrent.y - lastDrawn.y) > flashlightEpsilon {
            flashlightPositions[id] = newCurrent
            updateFlashlightPath(for: id)
        }

        if previousActive != activeFlashlightScreenID {
            for (otherId, otherEffect) in effectViews where otherId != id {
                parkFlashlightOffscreen(for: otherId, effect: otherEffect)
                otherEffect.layer?.mask = nil
            }
        }

        // Dynamic FPS: if nearly stationary, reduce FPS; if moving, restore to 60, with cooldown
        let distToTarget = hypot(targetLocal.x - newCurrent.x, targetLocal.y - newCurrent.y)
        let desiredFPS = distToTarget < 0.75 ? 30 : 60
        let now = CACurrentMediaTime()
        if desiredFPS != lastDesiredFPS {
            lastDesiredFPS = desiredFPS
            lastFPSChangeTime = now
        }
        if desiredFPS != flashlightFPS && (now - lastFPSChangeTime) >= fpsChangeCooldown {
            flashlightFPS = desiredFPS
        }
    }

    private func updateFlashlightVisibility() {
        if !isFlashlightEnabled {
            teardownFlashlight()
            return
        }
        let controlHeld = NSEvent.modifierFlags.contains(.control)
        for (id, effect) in effectViews {
            if controlHeld {
                if effect.layer?.mask == nil {
                    effect.layer?.mask = flashlightMasks[id]
                }
            } else {
                parkFlashlightOffscreen(for: id, effect: effect)
                effect.layer?.mask = nil
            }
        }
    }

    private func updateFlashlightPath() {
        guard isFlashlightEnabled else { return }
        let controlHeld = NSEvent.modifierFlags.contains(.control)
        if controlHeld, let activeId = activeFlashlightScreenID, let effect = effectViews[activeId] {
            // Ensure mask is attached for active screen
            if let mask = flashlightMasks[activeId], effect.layer?.mask == nil {
                effect.layer?.mask = mask
            }
            updateFlashlightPath(for: activeId)
            // Park all other screens offscreen and detach
            for (otherId, otherEffect) in effectViews where otherId != activeId {
                parkFlashlightOffscreen(for: otherId, effect: otherEffect)
                otherEffect.layer?.mask = nil
            }
        } else {
            // Not actively held: park all offscreen and detach masks
            for (id, effect) in effectViews {
                parkFlashlightOffscreen(for: id, effect: effect)
                effect.layer?.mask = nil
            }
        }
    }

    private func updateFlashlightPath(for id: CGDirectDisplayID) {
        guard isFlashlightEnabled else { return }
        guard let effect = effectViews[id] else { return }
        let controlHeld = NSEvent.modifierFlags.contains(.control)
        guard controlHeld, let maskLayer = flashlightMasks[id] else {
            parkFlashlightOffscreen(for: id, effect: effect)
            effect.layer?.mask = nil
            return
        }
        let bounds = effect.bounds
        let center = flashlightPositions[id] ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addEllipse(in: CGRect(x: center.x - flashlightRadius, y: center.y - flashlightRadius, width: flashlightRadius * 2, height: flashlightRadius * 2))
        maskLayer.path = path
    }

    // MARK: MARK: Overlay Creation
    private func createOrUpdateOverlays() {
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let window = overlayWindows[id] ?? {
                let w = NSWindow(
                    contentRect: screen.frame,
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false,
                    screen: screen
                )
                w.isOpaque = false
                w.backgroundColor = .clear
                w.ignoresMouseEvents = true
                w.level = .normal
                w.collectionBehavior = [
                    .fullScreenNone,
                    .transient,
                    .auxiliary,
                    .ignoresCycle
                ]
                overlayWindows[id] = w
                return w
            }()

            if let existingEffect = window.contentView as? NSVisualEffectView {
                existingEffect.subviews.forEach { $0.removeFromSuperview() }
                existingEffect.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
            }

            let effect: NSVisualEffectView = {
                if let existing = window.contentView as? NSVisualEffectView {
                    existing.frame = window.contentView?.bounds ?? .zero
                    return existing
                } else {
                    return NSVisualEffectView(frame: window.contentView?.bounds ?? .zero)
                }
            }()

            effect.material = blurMaterial
            effect.blendingMode = blurBlending
            effect.state = blurState
            effect.alphaValue = blurStrength
            effect.autoresizingMask = [.width, .height]
            effect.wantsLayer = true

            if window.contentView !== effect {
                window.contentView = effect
            }

            if let existingColor = colorLayers[id] {
                existingColor.removeFromSuperlayer()
                colorLayers.removeValue(forKey: id)
            }

            let color = CALayer()
            color.frame = effect.bounds
            color.backgroundColor = overlayColor.cgColor
            color.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            effect.layer?.addSublayer(color)

            window.alphaValue = 1
            // MARK: ensure overlay participates correctly with frontmost ordering logic
            window.orderFront(nil)

            effectViews[id] = effect
            colorLayers[id] = color

            // Flashlight mask setup
            if let existingMask = flashlightMasks[id] {
                existingMask.removeFromSuperlayer()
                flashlightMasks.removeValue(forKey: id)
            }

            // Alten Code löschen/auskommentieren:
            let maskLayer = CAShapeLayer()
            maskLayer.frame = effect.bounds
            maskLayer.fillRule = .evenOdd
            maskLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

            // Initialize mask path offscreen to avoid initial redraw cost
            if isFlashlightEnabled {
                let bounds = effect.bounds
                let offscreenCenter = CGPoint(x: -10_000, y: -10_000)
                let path = CGMutablePath()
                path.addRect(bounds)
                path.addEllipse(in: CGRect(x: offscreenCenter.x - flashlightRadius, y: offscreenCenter.y - flashlightRadius, width: flashlightRadius * 2, height: flashlightRadius * 2))
                maskLayer.path = path
                flashlightMasks[id] = maskLayer
                // Do not attach mask yet; attach only when control is held in updateFlashlightVisibility()
                effect.layer?.mask = nil
            } else {
                effect.layer?.mask = nil
            }

            window.setFrame(screen.frame, display: true)
        }
    }

    private func makeGrainLayer(for view: NSVisualEffectView) -> CALayer? {
        guard
            let img = NSImage(named: "grain"),
            let cgImage = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return nil }

        let layer = GrainPatternLayer(grainImage: cgImage, seed: grainSeed)
        layer.frame = view.bounds
        layer.contentsScale = backingScale(for: view)
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        return layer
    }

    private func backingScale(for view: NSView) -> CGFloat {
        view.window?.backingScaleFactor
            ?? view.window?.screen?.backingScaleFactor
            ?? NSScreen.main?.backingScaleFactor
            ?? 2
    }

    // MARK: MARK: Frontmost Handling
    private func startKeyWindowPolling() {
        guard keyWindowTimer == nil else { return }
        keyWindowTimer?.invalidate()
        keyWindowTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.updateFrontmostWindow()
        }
    }

    private var lastFrontmostWindowNumber: Int?

    private func updateFrontmostWindow() {
        guard isEnabled else { return }
        // MARK: Frontmost App ermitteln
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }
        let bundleID = frontApp.bundleIdentifier ?? ""
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if bundleID == "com.mexelrobi.Blurrius" {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.25
                    self.overlayWindows.values.forEach { $0.animator().alphaValue = 1.0 }
                })
                return
            }
            // MARK: Immer Finder ignorieren + andere ignorierte Apps
            if bundleID == "com.apple.finder" || self.ignoredApps.contains(bundleID) {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.25
                    self.overlayWindows.values.forEach { $0.animator().alphaValue = 0 }
                })
                return
            }
            // MARK: Alle Fenster der Frontmost-App suchen
            let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
            guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return }
            // MARK: Fenster der Frontmost-App
            let frontWindows = list.filter {
                // Nur Fenster der Frontmost-App
                guard
                    let pid = $0[kCGWindowOwnerPID as String] as? pid_t,
                    pid == frontApp.processIdentifier
                else { return false }

                // Muss sichtbar sein
                let alpha = ($0[kCGWindowAlpha as String] as? Double) ?? 0
                guard alpha > 0 else { return false }
                // NUR normale Fenster (kein Menü, kein Hover, kein Popover)
                let layer = ($0[kCGWindowLayer as String] as? Int) ?? 0
                guard layer == 0 else { return false }

                return true
            }
            // MARK: Wenn die App mindestens ein sichtbares Fenster hat
            if frontWindows.contains(where: { (($0[kCGWindowAlpha as String] as? Double) ?? 0) > 0 }) {
                // MARK: Overlay einblenden
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.25
                    self.overlayWindows.values.forEach { $0.animator().alphaValue = 1.0 }
                    // MARK: Optional: unter das erste Fenster der App setzen
                    if let firstWin = frontWindows.first,
                       let num = firstWin[kCGWindowNumber as String] as? Int {
                        self.overlayWindows.values.forEach { $0.order(.below, relativeTo: num) }
                    }
                })
            } else {
                // MARK: Kein sichtbares Fenster → Overlay ausblenden
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.25
                    self.overlayWindows.values.forEach { $0.animator().alphaValue = 0 }
                })
            }
        }
    }


    // MARK: MARK: Rebuild Overlays
    @objc private func rebuildOverlays() {
        // MARK: Rebuild overlays in place without toggling isEnabled to avoid flicker when screens change
        guard isEnabled else { return }
        guard !isTransitioning else { return }
        isTransitioning = true
        // MARK: Fade out existing windows quickly (no state change)
        let windows = Array(overlayWindows.values)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            windows.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            guard let self = self else { return }
            // MARK: Tear down existing overlays without changing `isEnabled`
            self.overlayWindows.values.forEach { $0.orderOut(nil) }
            self.overlayWindows.removeAll()
            self.effectViews.removeAll()
            self.colorLayers.removeAll()
            self.grainLayers.removeAll()
            // MARK: Create fresh overlays for current screens
            self.createOrUpdateOverlays()
            self.updateOverlays()
            self.updateFrontmostWindow()
            self.updateFlashlightMonitoring()
            self.updateFlashlightVisibility()
            self.updateFlashlightPath()
            // MARK: Fade back in
            self.overlayWindows.values.forEach { window in
                window.alphaValue = 0
                window.makeKeyAndOrderFront(nil)
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.25
                    window.animator().alphaValue = 1
                })
            }
            self.isTransitioning = false
        })
    }
}
#endif
