#if os(macOS)
import AppKit
import ApplicationServices
import Combine
import CoreImage
import Foundation

final class GrainPatternLayer: CALayer {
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

final class CustomBackdropView: NSView {
    private var backdropLayer: CALayer?
    private var gaussianBlurFilter: NSObject?
    private var colorSaturateFilter: NSObject?

    var blurStrength: CGFloat = 40 {
        didSet { updateBackdropFilters() }
    }

    var ambientBlurEnabled: Bool = false {
        didSet { updateBackdropFilters() }
    }

    var saturationAmount: CGFloat = 1 {
        didSet { updateBackdropFilters() }
    }

    func animateBlurStrength(to value: CGFloat, duration: TimeInterval) {
        let start = blurStrength
        let target = min(max(value, 2), 80)
        blurStrength = target
        let animation = CABasicAnimation(keyPath: "filters.gaussianBlur.inputRadius")
        animation.fromValue = start
        animation.toValue = target
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        backdropLayer?.add(animation, forKey: "windowSwitchBlur")
    }

    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupBackdrop()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func layout() {
        super.layout()
        layer?.frame = bounds
        backdropLayer?.frame = bounds
    }

    func removeOverlaySublayers() {
        layer?.sublayers?.forEach { sublayer in
            if sublayer !== backdropLayer {
                sublayer.removeFromSuperlayer()
            }
        }
    }

    private func setupBackdrop() {
        let rootLayer = layer ?? CALayer()
        rootLayer.frame = bounds
        rootLayer.masksToBounds = true
        layer = rootLayer

        guard let backdropClass = NSClassFromString("CABackdropLayer") as? CALayer.Type else { return }
        let backdrop = backdropClass.init()
        backdrop.frame = bounds
        backdrop.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        backdrop.setValue(true, forKey: "windowServerAware")
        
        if backdrop.responds(to: NSSelectorFromString("setDisablesOccludedBackdropBlurs:")) {
            backdrop.setValue(true, forKey: "disablesOccludedBackdropBlurs")
        }

        
        gaussianBlurFilter = makeCAFilter(type: "gaussianBlur")
        gaussianBlurFilter?.setValue(true, forKey: "inputNormalizeEdges")
        colorSaturateFilter = makeCAFilter(type: "colorSaturate")

        var filters: [Any] = []
        if let gaussianBlurFilter { filters.append(gaussianBlurFilter) }
        if let colorSaturateFilter { filters.append(colorSaturateFilter) }
        backdrop.filters = filters.isEmpty ? nil : filters
        rootLayer.insertSublayer(backdrop, at: 0)
        backdropLayer = backdrop
        updateBackdropFilters()
    }

    private func makeCAFilter(type: String) -> NSObject? {
        guard let filterClass = NSClassFromString("CAFilter") else { return nil }
        let selector = NSSelectorFromString("filterWithType:")
        guard (filterClass as AnyObject).responds(to: selector),
              let unmanaged = (filterClass as AnyObject).perform(selector, with: type) else { return nil }
        return unmanaged.takeUnretainedValue() as? NSObject
    }

    private func updateBackdropFilters() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ambientBoost: CGFloat = ambientBlurEnabled ? 1.25 : 1
        backdropLayer?.setValue(min(max(blurStrength * ambientBoost, 2), 80), forKeyPath: "filters.gaussianBlur.inputRadius")
        backdropLayer?.setValue(max(saturationAmount, 0), forKeyPath: "filters.colorSaturate.inputAmount")
        CATransaction.commit()
    }
}

private final class WindowSwitchCrossfadeMaskLayer: CALayer {
    private let backgroundAndOldLayer = CAShapeLayer()
    private let oldFadeMask = CALayer()
    private let oldFadeBackgroundLayer = CAShapeLayer()
    private let oldFadeWindowLayer = CAShapeLayer()
    private let newWindowLayer = CAShapeLayer()

    init(frame: CGRect, screenFrame: CGRect, scale: CGFloat, previousWindowRects: [CGRect], currentWindowRects: [CGRect]) {
        super.init()
        self.frame = frame
        backgroundColor = nil
        contentsScale = scale
        isOpaque = false

        backgroundAndOldLayer.frame = bounds
        backgroundAndOldLayer.path = makeEvenOddPath(
            bounds: bounds,
            screenFrame: screenFrame,
            excludedRects: currentWindowRects
        )
        backgroundAndOldLayer.fillColor = NSColor.white.cgColor
        backgroundAndOldLayer.fillRule = .evenOdd
        backgroundAndOldLayer.opacity = 1

        oldFadeMask.frame = bounds
        oldFadeMask.backgroundColor = nil
        oldFadeMask.isOpaque = false
        oldFadeBackgroundLayer.frame = bounds
        oldFadeBackgroundLayer.path = makeEvenOddPath(
            bounds: bounds,
            screenFrame: screenFrame,
            excludedRects: previousWindowRects
        )
        oldFadeBackgroundLayer.fillColor = NSColor.white.cgColor
        oldFadeBackgroundLayer.fillRule = .evenOdd
        oldFadeBackgroundLayer.opacity = 1
        configureWindowLayer(oldFadeWindowLayer, rects: previousWindowRects, screenFrame: screenFrame, opacity: 0)
        oldFadeMask.addSublayer(oldFadeBackgroundLayer)
        oldFadeMask.addSublayer(oldFadeWindowLayer)
        backgroundAndOldLayer.mask = oldFadeMask

        configureWindowLayer(newWindowLayer, rects: currentWindowRects, screenFrame: screenFrame, opacity: 1)
        addSublayer(backgroundAndOldLayer)
        addSublayer(newWindowLayer)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func animateWindowCrossfade(duration: CFTimeInterval) {
        animateOpacity(oldFadeWindowLayer, from: 0, to: 1, duration: duration, key: "oldWindowBlurIn")
        animateOpacity(newWindowLayer, from: 1, to: 0, duration: duration, key: "newWindowBlurOut")
    }

    private func makeEvenOddPath(bounds: CGRect, screenFrame: CGRect, excludedRects: [CGRect]) -> CGPath {
        let path = CGMutablePath()
        path.addRect(bounds)
        for rect in excludedRects {
            let visibleRect = rect.intersection(screenFrame)
            guard !visibleRect.isNull, !visibleRect.isEmpty else { continue }
            let localRect = visibleRect.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
            path.addRoundedRect(in: localRect, cornerWidth: 10, cornerHeight: 10)
        }
        return path
    }

    private func configureWindowLayer(_ layer: CAShapeLayer, rects: [CGRect], screenFrame: CGRect, opacity: Float) {
        let path = CGMutablePath()
        for rect in rects {
            let visibleRect = rect.intersection(screenFrame)
            guard !visibleRect.isNull, !visibleRect.isEmpty else { continue }
            let localRect = visibleRect.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
            path.addRoundedRect(in: localRect, cornerWidth: 10, cornerHeight: 10)
        }
        layer.frame = bounds
        layer.path = path
        layer.fillColor = NSColor.white.cgColor
        layer.opacity = opacity
    }

    private func animateOpacity(
        _ layer: CAShapeLayer,
        from startOpacity: Float,
        to endOpacity: Float,
        duration: CFTimeInterval,
        key: String
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = endOpacity
        CATransaction.commit()
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = startOpacity
        animation.toValue = endOpacity
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: key)
    }
}

private final class SoftFlashlightMaskLayer: CALayer {
    private var cachedRadius: CGFloat = 0
    private var cachedScale: CGFloat = 0
    private var radialMaskImage: CGImage?
    private var centerLayer = CALayer()
    private var topLayer = CALayer()
    private var bottomLayer = CALayer()
    private var leftLayer = CALayer()
    private var rightLayer = CALayer()
    private let featherStart: CGFloat = 0.65
    private let padding: CGFloat = 4

    override init() {
        super.init()
        configureSublayers()
    }

    override init(layer: Any) {
        super.init(layer: layer)
        guard let source = layer as? SoftFlashlightMaskLayer,
              let sublayers, sublayers.count == 5 else { return }
        cachedRadius = source.cachedRadius
        cachedScale = source.cachedScale
        radialMaskImage = source.radialMaskImage
        centerLayer = sublayers[0]
        topLayer = sublayers[1]
        bottomLayer = sublayers[2]
        leftLayer = sublayers[3]
        rightLayer = sublayers[4]
    }

    required init?(coder: NSCoder) {
        return nil
    }

    private func configureSublayers() {
        centerLayer.contentsGravity = .resize
        for layer in [topLayer, bottomLayer, leftLayer, rightLayer] {
            layer.backgroundColor = NSColor.white.cgColor
        }
        addSublayer(centerLayer)
        addSublayer(topLayer)
        addSublayer(bottomLayer)
        addSublayer(leftLayer)
        addSublayer(rightLayer)
    }

    func update(center: CGPoint, radius: CGFloat, in bounds: CGRect) {
        let safeRadius = max(radius, 1)
        let scale = max(contentsScale, 1)
        let radiusChanged = cachedRadius != safeRadius || cachedScale != scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = bounds
        centerLayer.contentsScale = scale
        if radiusChanged || radialMaskImage == nil {
            radialMaskImage = makeRadialMaskImage(radius: safeRadius, scale: scale)
            cachedRadius = safeRadius
            cachedScale = scale
            centerLayer.contents = radialMaskImage
        }

        let snappedX = (center.x * scale).rounded() / scale
        let snappedY = (center.y * scale).rounded() / scale
        let snap: (CGFloat) -> CGFloat = { ($0 * scale).rounded() / scale }
        let snapRect: (CGRect) -> CGRect = { rect in
            let minX = snap(rect.minX)
            let minY = snap(rect.minY)
            let maxX = snap(rect.maxX)
            let maxY = snap(rect.maxY)
            return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
        }

        let paddedSquare = CGRect(
            x: snap(snappedX - safeRadius - padding),
            y: snap(snappedY - safeRadius - padding),
            width: snap(snappedX + safeRadius + padding) - snap(snappedX - safeRadius - padding),
            height: snap(snappedY + safeRadius + padding) - snap(snappedY - safeRadius - padding)
        )
        centerLayer.frame = snapRect(paddedSquare)

        let innerSquare = CGRect(
            x: snap(snappedX - safeRadius),
            y: snap(snappedY - safeRadius),
            width: snap(snappedX + safeRadius) - snap(snappedX - safeRadius),
            height: snap(snappedY + safeRadius) - snap(snappedY - safeRadius)
        )
        let visibleSquare = innerSquare.intersection(bounds)
        if visibleSquare.isNull || visibleSquare.isEmpty {
            topLayer.frame = snapRect(bounds)
            bottomLayer.frame = .zero
            leftLayer.frame = .zero
            rightLayer.frame = .zero
        } else {
            topLayer.frame = snapRect(CGRect(
                x: bounds.minX,
                y: snap(visibleSquare.maxY),
                width: bounds.width,
                height: max(0, bounds.maxY - snap(visibleSquare.maxY))
            ))
            bottomLayer.frame = snapRect(CGRect(
                x: bounds.minX,
                y: bounds.minY,
                width: bounds.width,
                height: max(0, snap(visibleSquare.minY) - bounds.minY)
            ))
            leftLayer.frame = snapRect(CGRect(
                x: bounds.minX,
                y: snap(visibleSquare.minY),
                width: max(0, snap(visibleSquare.minX) - bounds.minX),
                height: snap(visibleSquare.maxY) - snap(visibleSquare.minY)
            ))
            rightLayer.frame = snapRect(CGRect(
                x: snap(visibleSquare.maxX),
                y: snap(visibleSquare.minY),
                width: max(0, bounds.maxX - snap(visibleSquare.maxX)),
                height: snap(visibleSquare.maxY) - snap(visibleSquare.minY)
            ))
        }
        CATransaction.commit()
    }

    func parkOffscreen(in bounds: CGRect, radius: CGFloat) {
        update(center: CGPoint(x: -10_000, y: -10_000), radius: radius, in: bounds)
    }

    private func makeRadialMaskImage(radius: CGFloat, scale: CGFloat) -> CGImage? {
        let pixelDiameter = max(Int(((radius + padding) * 2 * scale).rounded(.up)), 1)
        guard let context = CGContext(
            data: nil,
            width: pixelDiameter,
            height: pixelDiameter,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let pixelRadius = radius * scale
        let imageBounds = CGRect(x: 0, y: 0, width: pixelDiameter, height: pixelDiameter)
        let imageCenter = CGPoint(x: CGFloat(pixelDiameter) / 2, y: CGFloat(pixelDiameter) / 2)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(imageBounds)

        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [NSColor.clear.cgColor, NSColor.clear.cgColor, NSColor.white.cgColor] as CFArray,
            locations: [0, Double(featherStart), 1]
        ) else { return context.makeImage() }

        context.setBlendMode(.copy)
        context.drawRadialGradient(
            gradient,
            startCenter: imageCenter,
            startRadius: 0,
            endCenter: imageCenter,
            endRadius: pixelRadius,
            options: []
        )
        return context.makeImage()
    }
}

private enum SystemUIBackupKeys {
    static let dock = "systemUI.original.dockAutohide"
    static let menu = "systemUI.original.menuBarAutohide"
    static let hasBackup = "systemUI.original.exists"
}

struct AppGroup: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var bundleIDs: [String]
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
    @Published var ignoredApps: [String] = [] {
        didSet {
            // MARK: Änderungen sofort speichern
            UserDefaults.standard.set(ignoredApps, forKey: "ignoredApps")
            // MARK: Overlay ggf. sofort anpassen
            updateFrontmostWindow()
        }
    }

    @Published var appGroups: [AppGroup] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(appGroups) {
                UserDefaults.standard.set(data, forKey: "appGroups")
            }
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
            updateAmbientMasks(for: currentFrontmostWindowBounds)
        }
    }

    @Published var isAmbientModeEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(isAmbientModeEnabled, forKey: "isAmbientModeEnabled")
            effectViews.values.forEach { $0.ambientBlurEnabled = isAmbientModeEnabled }
            if isAmbientModeEnabled { clearActiveWindowSwitchTransition() }
            updateAmbientMasks(for: currentFrontmostWindowBounds)
        }
    }

    @Published var ambientSpread: CGFloat = 320 {
        didSet {
            UserDefaults.standard.set(Double(ambientSpread), forKey: "ambientSpread")
            updateAmbientMasks(for: currentFrontmostWindowBounds)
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
    private var mouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var focusClickEventTap: CFMachPort?
    private var focusClickRunLoopSource: CFRunLoopSource?
    private var lastMouseClickTime: CFTimeInterval = 0
    private var modifierFlagsMonitor: Any?
    private var localModifierFlagsMonitor: Any?
    private var flashlightMasks: [CGDirectDisplayID: SoftFlashlightMaskLayer] = [:]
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

    @Published var blurStrength: CGFloat = 40 {
        didSet {
            updateBlurStrength()
            UserDefaults.standard.set(Double(blurStrength), forKey: "blurStrength")
            UserDefaults.standard.set(true, forKey: "blurStrengthUsesRadius")
        }
    }

    @Published var backdropSaturation: CGFloat = 1 {
        didSet {
            effectViews.values.forEach { $0.saturationAmount = backdropSaturation }
            UserDefaults.standard.set(Double(backdropSaturation), forKey: "backdropSaturation")
        }
    }

    @Published var isEnabled: Bool = false
    

    // MARK: MARK: Internal Storage
    // MARK: MARK: - Internal
    private var overlayWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var effectViews: [CGDirectDisplayID: CustomBackdropView] = [:]
    private var windowSwitchCrossfadeMasks: [CGDirectDisplayID: CALayer] = [:]
    private var lastActiveWindowRects: [CGRect] = []
    private var transitionToken = UUID()
    private var transitionTriggerPID: pid_t?
    private var transitionTriggerTime: CFTimeInterval = 0
    private var colorLayers: [CGDirectDisplayID: CALayer] = [:]
    private var grainLayers: [CGDirectDisplayID: CALayer] = [:]
    private var ambientMaskLayers: [CGDirectDisplayID: CALayer] = [:]
    private var ambientMaskRects: [CGDirectDisplayID: CGRect] = [:]
    private let ambientMaskCIContext = CIContext(options: [.cacheIntermediates: false])
    private var currentFrontmostWindowBounds: CGRect?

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

    private func installFocusClickEventTap() {
        guard focusClickEventTap == nil else { return }
        let eventMask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<BlurOverlayManager>.fromOpaque(refcon).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = manager.focusClickEventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }
                guard type == .leftMouseDown else { return Unmanaged.passUnretained(event) }

                manager.lastMouseClickTime = CACurrentMediaTime()
                return manager.shouldSwallowFocusClick(at: event.location)
                    ? nil
                    : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }

        focusClickEventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        focusClickRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func removeFocusClickEventTap() {
        if let source = focusClickRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            focusClickRunLoopSource = nil
        }
        if let tap = focusClickEventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            focusClickEventTap = nil
        }
    }

    private func shouldSwallowFocusClick(at location: CGPoint) -> Bool {
        guard lastOverlayVisibility == true else { return false }
        guard !NSApp.windows.contains(where: { window in
            window.isVisible && !overlayWindows.values.contains(window)
        }) else { return false }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        guard let targetWindow = windows.first(where: { window in
            guard ((window[kCGWindowAlpha as String] as? Double) ?? 0) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary else { return false }
            var rect = CGRect.zero
            return CGRectMakeWithDictionaryRepresentation(bounds, &rect) && rect.contains(location)
        }),
        ((targetWindow[kCGWindowLayer as String] as? Int) == 0),
        let targetPID = targetWindow[kCGWindowOwnerPID as String] as? pid_t,
        let targetApp = NSRunningApplication(processIdentifier: targetPID),
        let bundleID = targetApp.bundleIdentifier,
        !lastVisibleBundleIDs.contains(bundleID),
        bundleID != "com.apple.finder",
        bundleID != "com.mexelrobi.Blurrius",
        !ignoredApps.contains(bundleID) else { return false }

        let boundsDictionary = targetWindow[kCGWindowBounds as String] as? NSDictionary
        var targetBounds = CGRect.zero
        guard let boundsDictionary,
              CGRectMakeWithDictionaryRepresentation(boundsDictionary, &targetBounds) else { return false }

        DispatchQueue.main.async { [weak self, targetApp] in
            guard let self else { return }
            targetApp.activate(options: [])
            self.raiseAccessibilityWindow(processIdentifier: targetPID, matching: targetBounds, clickLocation: location)
        }
        return true
    }

    private func raiseAccessibilityWindow(processIdentifier: pid_t, matching targetBounds: CGRect, clickLocation: CGPoint) {
        let appElement = AXUIElementCreateApplication(processIdentifier)
        var windowsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
              let windows = windowsValue as? [AXUIElement] else { return }

        var closestWindow: AXUIElement?
        var closestDifference = CGFloat.greatestFiniteMagnitude
        for window in windows {
            var positionValue: CFTypeRef?
            var sizeValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
                  AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
                  let positionValue = positionValue as! AXValue?,
                  let sizeValue = sizeValue as! AXValue? else { continue }
            var position = CGPoint.zero
            var size = CGSize.zero
            guard AXValueGetValue(positionValue, .cgPoint, &position),
                  AXValueGetValue(sizeValue, .cgSize, &size) else { continue }

            let frame = CGRect(origin: position, size: size)
            guard frame.contains(clickLocation) else { continue }
            let difference = abs(frame.minX - targetBounds.minX)
                + abs(frame.minY - targetBounds.minY)
                + abs(frame.width - targetBounds.width)
                + abs(frame.height - targetBounds.height)
            if difference < closestDifference {
                closestDifference = difference
                closestWindow = window
            }
        }

        if let closestWindow {
            AXUIElementPerformAction(closestWindow, kAXRaiseAction as CFString)
        }
    }

    private func handleMouseDownEvent() {
        lastMouseClickTime = CACurrentMediaTime()
        updateFrontmostWindow()
        DispatchQueue.main.async { [weak self] in
            self?.updateFrontmostWindow()
        }
    }

    private func startMouseDownMonitoring() {
        stopMouseDownMonitoring()
        let mouseDownEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDownEvents) { [weak self] _ in
            self?.handleMouseDownEvent()
        }
        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseDownEvents) { [weak self] event in
            self?.handleMouseDownEvent()
            return event
        }
    }

    private func stopMouseDownMonitoring() {
        if let monitor = mouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            mouseDownMonitor = nil
        }
        if let monitor = localMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseDownMonitor = nil
        }
        lastMouseClickTime = 0
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        removeFocusClickEventTap()
        if let monitor = mouseMoveMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = mouseDownMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = localMouseDownMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = modifierFlagsMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = localModifierFlagsMonitor { NSEvent.removeMonitor(monitor) }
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
                self.installFocusClickEventTap()
                self.startMouseDownMonitoring()
                self.createOrUpdateOverlays()
                self.updateOverlays()
                self.updateFlashlightMonitoring()
                self.updateFlashlightVisibility()
                // Ensure flashlight starts offscreen on enable
                for (id, effect) in self.effectViews {
                    self.parkFlashlightOffscreen(for: id, effect: effect)
                }
                self.lastFrontmostWindowNumber = nil
                self.lastFocusedPID = nil
                self.lastHighestWindowNumber = nil
                self.lastVisibleBundleIDs = []
                self.lastBroughtGroupToFrontForIDs = []
                self.lastActiveWindowRects = []
                self.lastOverlayVisibility = false
                self.startKeyWindowPolling()
                self.overlayWindows.values.forEach { window in
                    window.animations = [:]
                    window.alphaValue = 0
                }
                self.updateFrontmostWindow()
                self.isTransitioning = false
            }
        }
    }

    func disable() {
        removeFocusClickEventTap()
        stopMouseDownMonitoring()
        lastVisibleBundleIDs = []
        lastBroughtGroupToFrontForIDs = []
        guard isEnabled else { return }
        isTransitioning = true
        teardownTransitionOverlays()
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
                self.lastFrontmostWindowNumber = nil
                self.lastFocusedPID = nil
                self.lastHighestWindowNumber = nil
                self.lastVisibleBundleIDs = []
                self.lastBroughtGroupToFrontForIDs = []
                self.lastActiveWindowRects = []
                self.lastOverlayVisibility = nil
                self.transitionTriggerPID = nil
                self.transitionTriggerTime = 0
                self.isEnabled = false
                self.isTransitioning = false
            }
        }
    }


    // MARK: MARK: Defaults
    private func loadDefaults() {
        let d = UserDefaults.standard
        grainIntensity = CGFloat(d.double(forKey: "grainIntensity"))
        let storedBlurStrength = d.double(forKey: "blurStrength")
        if d.object(forKey: "blurStrength") == nil {
            blurStrength = 40
        } else if d.bool(forKey: "blurStrengthUsesRadius") {
            blurStrength = CGFloat(storedBlurStrength)
        } else {
            let legacyStrength = storedBlurStrength == 0 ? 1 : min(max(storedBlurStrength, 0), 1)
            blurStrength = CGFloat(legacyStrength * 80)
        }
        blurStrength = min(max(blurStrength, 2), 80)
        if d.object(forKey: "backdropSaturation") != nil {
            backdropSaturation = CGFloat(min(max(d.double(forKey: "backdropSaturation"), 0), 2))
        }

        appHidesDock = d.bool(forKey: "appHidesDock")
        appHidesMenuBar = d.bool(forKey: "appHidesMenuBar")
        isAmbientModeEnabled = d.bool(forKey: "isAmbientModeEnabled")
        let savedAmbientSpread = d.double(forKey: "ambientSpread")
        ambientSpread = savedAmbientSpread > 0 ? CGFloat(min(max(savedAmbientSpread, 120), 700)) : 320

        if let data = d.data(forKey: "overlayColor"),
           let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) {
            overlayColor = c
        }
        
        if let savedIgnored = d.array(forKey: "ignoredApps") as? [String] {
            ignoredApps = savedIgnored
        }

        if let data = d.data(forKey: "appGroups"),
           let savedGroups = try? JSONDecoder().decode([AppGroup].self, from: data) {
            appGroups = savedGroups
        }

        isFlashlightEnabled = d.bool(forKey: "isFlashlightEnabled")
        let fr = d.double(forKey: "flashlightRadius")
        if fr > 0 { flashlightRadius = CGFloat(fr) }
        
    }

    func createAppGroup(name: String) {
        appGroups.append(AppGroup(id: UUID(), name: name, bundleIDs: []))
    }

    func deleteAppGroup(id: UUID) {
        appGroups.removeAll { $0.id == id }
    }

    func addApp(bundleID: String, to groupID: UUID) {
        guard let index = appGroups.firstIndex(where: { $0.id == groupID }),
              !appGroups[index].bundleIDs.contains(bundleID) else { return }
        appGroups[index].bundleIDs.append(bundleID)
    }

    func removeApp(bundleID: String, from groupID: UUID) {
        guard let index = appGroups.firstIndex(where: { $0.id == groupID }) else { return }
        appGroups[index].bundleIDs.removeAll { $0 == bundleID }
    }

    func groupBundleIDs(for activeBundleID: String) -> Set<String> {
        let matchingGroups = appGroups.filter { $0.bundleIDs.contains(activeBundleID) }
        guard !matchingGroups.isEmpty else { return [activeBundleID] }
        return Set(matchingGroups.flatMap(\.bundleIDs))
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
        updateAmbientMasks(for: currentFrontmostWindowBounds)
        updateFlashlightVisibility()
        updateFlashlightPath()
    }

    private func updateBlurStrength() {
        effectViews.values.forEach {
            $0.ambientBlurEnabled = isAmbientModeEnabled
            $0.blurStrength = blurStrength
        }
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

    private var isFlashlightCurrentlyHeld: Bool {
        isFlashlightEnabled && NSEvent.modifierFlags.contains(.control)
    }

    private func applyMaskComposition(for id: CGDirectDisplayID, effect: CustomBackdropView) {
        if let crossfadeMask = windowSwitchCrossfadeMasks[id] {
            effect.layer?.mask = crossfadeMask
            return
        }
        let controlHeld = isFlashlightCurrentlyHeld
        let flashlightLayer = flashlightMasks[id]

        if isAmbientModeEnabled {
            guard let ambientLayer = ambientMaskLayers[id] else {
                effect.layer?.mask = nil
                return
            }
            ambientLayer.mask = controlHeld && activeFlashlightScreenID == id ? flashlightLayer : nil
            effect.layer?.mask = ambientLayer
        } else {
            ambientMaskLayers[id]?.mask = nil
            effect.layer?.mask = controlHeld ? flashlightLayer : nil
        }
    }

    private func restoreAmbientMask(for id: CGDirectDisplayID, effect: CustomBackdropView) {
        applyMaskComposition(for: id, effect: effect)
    }

    private func makeAmbientMaskImage(
        size: CGSize,
        activeWindowRect: CGRect,
        spread: CGFloat,
        scale: CGFloat
    ) -> CGImage? {
        let pixelWidth = max(Int((size.width * scale).rounded(.up)), 1)
        let pixelHeight = max(Int((size.height * scale).rounded(.up)), 1)
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.scaleBy(x: scale, y: scale)
        context.clear(CGRect(origin: .zero, size: size))
        let expandedRect = activeWindowRect.insetBy(dx: -spread * 0.35, dy: -spread * 0.35)
        let roundedRect = CGPath(roundedRect: expandedRect, cornerWidth: 24, cornerHeight: 24, transform: nil)
        context.addPath(roundedRect)
        context.setFillColor(NSColor.white.cgColor)
        context.fillPath()
        guard let baseImage = context.makeImage() else { return nil }

        let inputImage = CIImage(cgImage: baseImage)
        let blurRadius = spread * 0.45
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return baseImage }
        filter.setValue(inputImage.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(blurRadius * scale, forKey: kCIInputRadiusKey)
        guard let outputImage = filter.outputImage?.cropped(to: inputImage.extent) else { return baseImage }
        return ambientMaskCIContext.createCGImage(outputImage, from: inputImage.extent) ?? baseImage
    }

    private func updateAmbientMasks(for windowBounds: CGRect?) {
        guard isAmbientModeEnabled, let windowBounds else {
            ambientMaskLayers.removeAll()
            ambientMaskRects.removeAll()
            for (id, effect) in effectViews {
                restoreAmbientMask(for: id, effect: effect)
            }
            return
        }

        let spread = min(max(ambientSpread, 120), 700)
        for (id, effect) in effectViews {
            guard let screen = NSScreen.screens.first(where: {
                ($0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID) == id
            }) else { continue }

            let cgRect = windowBounds
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let cocoaY = primaryHeight - cgRect.maxY
            let cocoaWindowRect = CGRect(
                x: cgRect.minX,
                y: cocoaY,
                width: cgRect.width,
                height: cgRect.height
            )
            // CGWindowBounds uses a top-left origin; subtract this screen's Cocoa origin for view-local coordinates.
            let localWindowRect = cocoaWindowRect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            let activeWindowRect = localWindowRect
            let solidRect = activeWindowRect.insetBy(dx: -spread * 0.35, dy: -spread * 0.35)
            let haloRect = activeWindowRect.insetBy(dx: -spread, dy: -spread)
            guard haloRect.intersects(effect.bounds) else {
                ambientMaskLayers.removeValue(forKey: id)
                ambientMaskRects.removeValue(forKey: id)
                restoreAmbientMask(for: id, effect: effect)
                continue
            }

            if ambientMaskRects[id] != solidRect || ambientMaskLayers[id] == nil {
                let scale = backingScale(for: effect)
                let imageSize = CGSize(width: effect.bounds.width, height: effect.bounds.height)
                guard let image = makeAmbientMaskImage(
                    size: imageSize,
                    activeWindowRect: activeWindowRect,
                    spread: spread,
                    scale: scale
                ) else { continue }

                let mask = CALayer()
                mask.frame = effect.bounds
                mask.contents = image
                mask.contentsGravity = .resize
                mask.contentsScale = scale
                ambientMaskLayers[id] = mask
                ambientMaskRects[id] = solidRect
            }

            applyMaskComposition(for: id, effect: effect)
        }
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
        modifierFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] _ in
            DispatchQueue.main.async {
                self?.checkControlModifierAndUpdateTimer()
            }
        }
        localModifierFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.checkControlModifierAndUpdateTimer()
            return event
        }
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
        if let monitor = modifierFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            modifierFlagsMonitor = nil
        }
        if let monitor = localModifierFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            localModifierFlagsMonitor = nil
        }
    }

    private func checkControlModifierAndUpdateTimer() {
        let isControlHeld = NSEvent.modifierFlags.contains(.control)
        if isFlashlightEnabled && isControlHeld {
            if flashlightTimer == nil {
                startFlashlightTimer()
                flashlightTick()
            }
        } else {
            if flashlightTimer != nil {
                // Gentle deactivate: stop timer and park flashlight offscreen, keep masks/state
                stopFlashlightTimer()
                for (id, effect) in effectViews {
                    parkFlashlightOffscreen(for: id, effect: effect)
                    restoreAmbientMask(for: id, effect: effect)
                }
                flashlightPositions.removeAll()
                flashlightCurrentPositions.removeAll()
                flashlightTargetPositions.removeAll()
                activeFlashlightScreenID = nil
            }
        }
    }

    private func stopFlashlightMonitoring() {
        if let monitor = mouseMoveMonitor { NSEvent.removeMonitor(monitor); mouseMoveMonitor = nil }
        stopFlashlightTimer()
        stopFlashlightIdleChecker()
    }

    private func teardownFlashlight() {
        ambientMaskLayers.values.forEach { $0.mask = nil }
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
    
    private func parkFlashlightOffscreen(for id: CGDirectDisplayID, effect: CustomBackdropView) {
        flashlightMasks[id]?.parkOffscreen(in: effect.bounds, radius: flashlightRadius)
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
        if flashlightPositions[id] == nil || hypot(newCurrent.x - lastDrawn.x, newCurrent.y - lastDrawn.y) > flashlightEpsilon {
            flashlightPositions[id] = newCurrent
            updateFlashlightPath(for: id)
        }
        applyMaskComposition(for: id, effect: effect)

        if previousActive != activeFlashlightScreenID {
            for (otherId, otherEffect) in effectViews where otherId != id {
                parkFlashlightOffscreen(for: otherId, effect: otherEffect)
                restoreAmbientMask(for: otherId, effect: otherEffect)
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
            if !controlHeld {
                parkFlashlightOffscreen(for: id, effect: effect)
            }
            applyMaskComposition(for: id, effect: effect)
        }
    }

    private func updateFlashlightPath() {
        guard isFlashlightEnabled else { return }
        let controlHeld = NSEvent.modifierFlags.contains(.control)
        if controlHeld, let activeId = activeFlashlightScreenID, effectViews[activeId] != nil {
            updateFlashlightPath(for: activeId)
            // Park all other screens offscreen and detach
            for (otherId, otherEffect) in effectViews where otherId != activeId {
                parkFlashlightOffscreen(for: otherId, effect: otherEffect)
                restoreAmbientMask(for: otherId, effect: otherEffect)
            }
        } else {
            // Not actively held: park all offscreen and detach masks
            for (id, effect) in effectViews {
                parkFlashlightOffscreen(for: id, effect: effect)
                restoreAmbientMask(for: id, effect: effect)
            }
        }
    }

    private func updateFlashlightPath(for id: CGDirectDisplayID) {
        guard isFlashlightEnabled else { return }
        guard let effect = effectViews[id] else { return }
        let controlHeld = NSEvent.modifierFlags.contains(.control)
        guard controlHeld, let maskLayer = flashlightMasks[id] else {
            parkFlashlightOffscreen(for: id, effect: effect)
            restoreAmbientMask(for: id, effect: effect)
            return
        }
        let bounds = effect.bounds
        let center = flashlightCurrentPositions[id]
            ?? flashlightPositions[id]
            ?? CGPoint(x: bounds.midX, y: bounds.midY)
        maskLayer.update(center: center, radius: flashlightRadius, in: bounds)
        applyMaskComposition(for: id, effect: effect)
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
            

            let effect: CustomBackdropView = {
                if let existing = window.contentView as? CustomBackdropView {
                    existing.frame = window.contentView?.bounds ?? .zero
                    existing.removeOverlaySublayers()
                    return existing
                } else {
                    return CustomBackdropView(frame: window.contentView?.bounds ?? .zero)
                }
            }()

            effect.ambientBlurEnabled = isAmbientModeEnabled
            effect.blurStrength = blurStrength
            effect.saturationAmount = backdropSaturation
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

            if let existingGrain = grainLayers[id] {
                existingGrain.removeFromSuperlayer()
                grainLayers.removeValue(forKey: id)
            }

            window.alphaValue = 0

            effectViews[id] = effect
            colorLayers[id] = color

            // Flashlight mask setup
            if let existingMask = flashlightMasks[id] {
                existingMask.removeFromSuperlayer()
                flashlightMasks.removeValue(forKey: id)
            }

            let maskLayer = SoftFlashlightMaskLayer()
            maskLayer.frame = effect.bounds
            maskLayer.contentsScale = backingScale(for: effect)
            maskLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

            if isFlashlightEnabled {
                maskLayer.parkOffscreen(in: effect.bounds, radius: flashlightRadius)
                flashlightMasks[id] = maskLayer
                effect.layer?.mask = nil
            } else {
                effect.layer?.mask = nil
            }

            window.setFrame(screen.frame, display: true)
        }
    }

    private func teardownTransitionOverlays() {
        transitionTriggerPID = nil
        transitionTriggerTime = 0
        clearActiveWindowSwitchTransition()
    }

    private func makeGrainLayer(for view: CustomBackdropView) -> CALayer? {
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
    private var lastFocusedPID: pid_t?
    private var lastHighestWindowNumber: Int?
    private var lastVisibleBundleIDs: Set<String> = []
    private var lastBroughtGroupToFrontForIDs: Set<String> = []
    private var lastOverlayVisibility: Bool?
    private var pendingEmptyBundleID: String?
    private var emptyBundleCheckID: UUID?

    private func raiseWindowsForGroup(visibleBundleIDs: Set<String>, keepingFrontmost frontApp: NSRunningApplication) {
        for app in NSWorkspace.shared.runningApplications {
            guard let appBundleID = app.bundleIdentifier,
                  visibleBundleIDs.contains(appBundleID),
                  app.processIdentifier != frontApp.processIdentifier,
                  !app.isHidden else { continue }
            let partnerElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetAttributeValue(
                partnerElement,
                kAXFrontmostAttribute as CFString,
                kCFBooleanTrue
            )
        }

        let frontAppElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        AXUIElementSetAttributeValue(
            frontAppElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )
    }

    private func updateFrontmostWindow(forceEmptyBundleID: String? = nil) {
        guard isEnabled, let frontApp = NSWorkspace.shared.frontmostApplication else { return }
        let bundleID = frontApp.bundleIdentifier ?? ""
        let isIgnored = bundleID == "com.apple.finder"
            || bundleID == "com.mexelrobi.Blurrius"
            || ignoredApps.contains(bundleID)
        var shouldShowOverlay = false
        var relativeWindowNumber: Int?
        var highestGroupWindowNumber: Int?
        var matchingWindowBounds: [CGRect] = []
        var activeWindowBounds: CGRect?
        var visibleBundleIDs: Set<String> = []

        if !isIgnored {
            if bundleID == "com.mexelrobi.Blurrius" {
                shouldShowOverlay = true
                overlayWindows.values.forEach { $0.orderFrontRegardless() }
                pendingEmptyBundleID = nil
                emptyBundleCheckID = nil
            } else {
                visibleBundleIDs = groupBundleIDs(for: bundleID)
                if visibleBundleIDs != lastVisibleBundleIDs {
                    lastBroughtGroupToFrontForIDs = []
                }
                if visibleBundleIDs.count > 1,
                   visibleBundleIDs != lastBroughtGroupToFrontForIDs {
                    lastBroughtGroupToFrontForIDs = visibleBundleIDs
                    raiseWindowsForGroup(visibleBundleIDs: visibleBundleIDs, keepingFrontmost: frontApp)
                }
                let visibleProcessIDs = Set(NSWorkspace.shared.runningApplications.compactMap { app -> pid_t? in
                    guard let runningBundleID = app.bundleIdentifier,
                          visibleBundleIDs.contains(runningBundleID) else { return nil }
                    return app.processIdentifier
                })
                let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
                let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
                let matchingWindows = windows.filter {
                    guard let pid = $0[kCGWindowOwnerPID as String] as? pid_t,
                          visibleProcessIDs.contains(pid),
                          (($0[kCGWindowAlpha as String] as? Double) ?? 0) > 0,
                          (($0[kCGWindowLayer as String] as? Int) ?? 0) == 0 else { return false }
                    return true
                }

                shouldShowOverlay = !matchingWindows.isEmpty
                highestGroupWindowNumber = matchingWindows.first?[kCGWindowNumber as String] as? Int
                relativeWindowNumber = matchingWindows.last?[kCGWindowNumber as String] as? Int
                let visibleWindowBounds = matchingWindows.compactMap { window -> CGRect? in
                    guard let bounds = window[kCGWindowBounds as String] as? NSDictionary else { return nil }
                    var rect = CGRect.zero
                    guard CGRectMakeWithDictionaryRepresentation(bounds, &rect), !rect.isEmpty else { return nil }
                    return rect
                }
                matchingWindowBounds = visibleWindowBounds
                activeWindowBounds = visibleWindowBounds.reduce(nil as CGRect?) { partial, rect in
                    partial.map { $0.union(rect) } ?? rect
                }
            }
        } else {
            pendingEmptyBundleID = nil
            emptyBundleCheckID = nil
        }

        if let number = relativeWindowNumber {
            if number != lastFrontmostWindowNumber {
                overlayWindows.values.forEach { $0.order(.below, relativeTo: number) }
                lastFrontmostWindowNumber = number
            }
        } else if pendingEmptyBundleID == nil {
            lastFrontmostWindowNumber = nil
        }

        if shouldShowOverlay, let highestGroupWindowNumber {
            let focusedPID = frontApp.processIdentifier
            let focusChanged = focusedPID != lastFocusedPID
                || highestGroupWindowNumber != lastHighestWindowNumber
            let now = CACurrentMediaTime()
            let isDuplicateTrigger = transitionTriggerPID == focusedPID
                && now - transitionTriggerTime < 0.12

            let currentWindowRects = matchingWindowBounds.map { cocoaScreenRect(from: $0) }
            let visibleBundleIDsChanged = visibleBundleIDs != lastVisibleBundleIDs
            if focusChanged, lastOverlayVisibility == true {
                if let lowestGroupWindowNumber = relativeWindowNumber {
                    overlayWindows.values.forEach { $0.order(.below, relativeTo: lowestGroupWindowNumber) }
                    lastFrontmostWindowNumber = lowestGroupWindowNumber
                }
                let recentMouseClick = lastMouseClickTime > 0 && now - lastMouseClickTime <= 0.6
                if visibleBundleIDsChanged, !isAmbientModeEnabled, recentMouseClick, !isDuplicateTrigger,
                   let lowestGroupWindowNumber = relativeWindowNumber {
                    startWindowSwitchTransition(
                        currentWindowRects: currentWindowRects,
                        previousWindowRects: lastActiveWindowRects,
                        highestWindowNumber: highestGroupWindowNumber,
                        lowestWindowNumber: lowestGroupWindowNumber
                    )
                    transitionTriggerPID = focusedPID
                    transitionTriggerTime = now
                } else {
                    clearActiveWindowSwitchTransition()
                }
            }
            lastActiveWindowRects = currentWindowRects
            lastFocusedPID = focusedPID
            lastHighestWindowNumber = highestGroupWindowNumber
        } else {
            lastFocusedPID = nil
            lastHighestWindowNumber = nil
            lastActiveWindowRects = []
            clearActiveWindowSwitchTransition()
        }

        if lastOverlayVisibility != shouldShowOverlay {
            lastOverlayVisibility = shouldShowOverlay
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                overlayWindows.values.forEach { $0.animator().alphaValue = shouldShowOverlay ? 1 : 0 }
            }
        }

        currentFrontmostWindowBounds = shouldShowOverlay ? activeWindowBounds : nil
        updateAmbientMasks(for: currentFrontmostWindowBounds)
        if visibleBundleIDs.isEmpty {
            lastBroughtGroupToFrontForIDs = []
        }
        lastVisibleBundleIDs = visibleBundleIDs
    }

    private func cocoaScreenRect(from cgRect: CGRect) -> CGRect {
        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(
            x: cgRect.minX,
            y: primaryScreenHeight - cgRect.maxY,
            width: cgRect.width,
            height: cgRect.height
        )
    }

    private func startWindowSwitchTransition(
        currentWindowRects: [CGRect],
        previousWindowRects: [CGRect],
        highestWindowNumber: Int,
        lowestWindowNumber: Int
    ) {
        guard !isAmbientModeEnabled else { return }
        let token = UUID()
        transitionToken = token

        for screen in NSScreen.screens {
            guard
                let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
                let window = overlayWindows[id],
                let effect = effectViews[id],
                let rootLayer = effect.layer
            else { continue }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let mask = WindowSwitchCrossfadeMaskLayer(
                frame: effect.bounds,
                screenFrame: screen.frame,
                scale: backingScale(for: effect),
                previousWindowRects: previousWindowRects,
                currentWindowRects: currentWindowRects
            )
            rootLayer.mask = mask
            windowSwitchCrossfadeMasks[id] = mask
            CATransaction.commit()
            window.order(.above, relativeTo: highestWindowNumber)
            mask.animateWindowCrossfade(duration: 0.36)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            guard let self, self.transitionToken == token else { return }
            self.overlayWindows.values.forEach { $0.order(.below, relativeTo: lowestWindowNumber) }
            self.lastFrontmostWindowNumber = lowestWindowNumber
            self.clearActiveWindowSwitchTransition(restoreWindowOrdering: false)
        }
    }

    private func clearActiveWindowSwitchTransition(restoreWindowOrdering: Bool = true) {
        transitionToken = UUID()
        let activeMasks = windowSwitchCrossfadeMasks
        windowSwitchCrossfadeMasks.removeAll()
        for (id, effect) in effectViews {
            guard let crossfadeMask = activeMasks[id],
                  effect.layer?.mask === crossfadeMask else { continue }
            restoreAmbientMask(for: id, effect: effect)
        }
        if restoreWindowOrdering, let windowNumber = lastFrontmostWindowNumber {
            overlayWindows.values.forEach { $0.order(.below, relativeTo: windowNumber) }
        }
    }

    // MARK: MARK: Rebuild Overlays
    @objc private func rebuildOverlays() {
        guard isEnabled, !isTransitioning else { return }
        isTransitioning = true
        teardownTransitionOverlays()
        let windows = Array(overlayWindows.values)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            windows.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.overlayWindows.values.forEach { $0.orderOut(nil) }
            self.overlayWindows.removeAll()
            self.effectViews.removeAll()
            self.colorLayers.removeAll()
            self.grainLayers.removeAll()
            self.flashlightMasks.removeAll()
            self.ambientMaskLayers.removeAll()
            self.ambientMaskRects.removeAll()
            self.createOrUpdateOverlays()
            self.updateOverlays()
            self.lastOverlayVisibility = nil
            self.lastFrontmostWindowNumber = nil
            self.lastFocusedPID = nil
            self.lastHighestWindowNumber = nil
            self.lastVisibleBundleIDs = []
            self.lastBroughtGroupToFrontForIDs = []
            self.lastActiveWindowRects = []
            self.updateFrontmostWindow()
            self.updateFlashlightMonitoring()
            self.updateFlashlightVisibility()
            self.updateFlashlightPath()
            // MARK: Fade back in
            self.overlayWindows.values.forEach { window in
                window.alphaValue = 0
                window.orderFrontRegardless()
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
