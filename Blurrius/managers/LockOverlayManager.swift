import Cocoa
import Quartz
import SwiftUI
import SkyLightWindow

/// Manages a persistent overlay window on all connected displays. The windows are created once and reused.
/// After the countdown finishes, the SwiftUI content is cleared and mouse events are let through.
final class LockOverlayManager {
    static let shared = LockOverlayManager()

    var blurManager: BlurOverlayManager?
    
    // Global event tap to block all input while overlay is active
    private var eventTap: CFMachPort? = nil
    private var eventTapRunLoopSource: CFRunLoopSource? = nil

    private var hasFinished: Bool = false
    private var overlayWindows: [CGDirectDisplayID: BorderlessWindow] = [:]
    private var isShowing: Bool = false
    private var lastDuration: Int = 0
    private var endDate: Date? = nil
    private var activeConfiguration: FocusModeOverlayConfiguration = .default

    var isFocusActive: Bool {
        guard let endDate else { return false }
        return isShowing && !hasFinished && endDate.timeIntervalSinceNow > 0
    }

    init() {
        // Observe screen parameter changes (resolution, arrangement, main screen changes)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(_didWakeNotification),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(_willSleepNotification),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        
    }

    deinit {
        stopBlockingInput()
        NotificationCenter.default.removeObserver(self)
    }

    /// Show (or update) the overlay on all connected screens. Reuses existing windows.
    /// - Parameter duration: countdown in seconds to show the overlay content.
    func show(duration: Int) {
        show(configuration: .default.with(duration: duration))
    }

    /// Show (or update) the overlay using a custom display configuration.
    func show(configuration: FocusModeOverlayConfiguration) {
        let normalizedConfiguration = configuration.normalized()
        let screens = NSScreen.screens
        isShowing = true
        hasFinished = false
        activeConfiguration = normalizedConfiguration
        endDate = Date().addingTimeInterval(TimeInterval(normalizedConfiguration.duration))
        startBlockingInput()
        lastDuration = normalizedConfiguration.duration
        // Ensure a window exists and is sized for every screen
        for screen in screens {
            let window = ensureWindow(for: screen)

            let remaining = max(0, Int((self.endDate ?? Date()).timeIntervalSinceNow.rounded()))
            window.contentView = makeOverlayView(remaining: remaining)

            // While showing, make sure clicks are blocked and window is visible.
            window.ignoresMouseEvents = false
            window.setFrame(screen.frame, display: true)
            window.makeKeyAndOrderFront(nil)
        }

        // Order out any windows whose screens are no longer present
        removeWindowsForDisconnectedDisplays()
    }

    /// Clears the content but keeps the windows alive for reuse. Also lets mouse events pass through.
    func hide() {
        isShowing = false
        expireOverlayUsingTimerFlow()
    }

    /// Simulates an immediate countdown expiry so hide uses the same completion path
    /// as a naturally finished timer.
    private func expireOverlayUsingTimerFlow() {
        guard !overlayWindows.isEmpty else {
            applyFinishedStateToOverlayWindows()
            return
        }

        hasFinished = false
        endDate = Date()

        for (_, window) in overlayWindows {
            window.contentView = makeOverlayView(remaining: 0)
        }
    }

    /// Matches the behavior used when the countdown reaches zero: stop input blocking,
    /// keep windows mounted, and only allow mouse events to pass through.
    private func applyFinishedStateToOverlayWindows() {
        hasFinished = true
        endDate = nil
        stopBlockingInput()
        for (_, window) in overlayWindows {
            window.ignoresMouseEvents = true
        }
    }

    // MARK: - Input blocking via CGEventTap
    private func startBlockingInput() {
        // If already installed, do nothing
        if eventTap != nil { return }

        // Build the event mask in smaller chunks to avoid type-checker blowups
        func eventMaskBit(_ type: CGEventType) -> CGEventMask {
            return 1 << type.rawValue
        }

        let mouseButtons: CGEventMask =
            eventMaskBit(.leftMouseDown) |
            eventMaskBit(.leftMouseUp) |
            eventMaskBit(.rightMouseDown) |
            eventMaskBit(.rightMouseUp) |
            eventMaskBit(.otherMouseDown) |
            eventMaskBit(.otherMouseUp)

        let mouseMovement: CGEventMask =
            eventMaskBit(.mouseMoved) |
            eventMaskBit(.leftMouseDragged) |
            eventMaskBit(.rightMouseDragged) |
            eventMaskBit(.otherMouseDragged) |
            eventMaskBit(.scrollWheel)

        let keyboard: CGEventMask =
            eventMaskBit(.keyDown) |
            eventMaskBit(.keyUp) |
            eventMaskBit(.flagsChanged)

        let mask: CGEventMask = mouseButtons | mouseMovement | keyboard

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            // If the tap is disabled by timeout or user input, re-enable it
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let userInfo {
                    let tap = Unmanaged<CFMachPort>.fromOpaque(userInfo).takeUnretainedValue()
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }
            // Swallow all events by returning nil
            return nil
        }

        // Create the event tap. We pass the tap itself back through userInfo so the callback can re-enable it.
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: nil
        ) else {
            // Could not create tap (likely missing accessibility permission)
            return
        }

        eventTap = tap

        // Now that we have the tap, re-create the run loop source and enable using this tap.
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        eventTapRunLoopSource = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopBlockingInput() {
        if let source = eventTapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            eventTapRunLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    @objc private func handleScreenParametersChanged() {
        let screens = NSScreen.screens
        // Ensure a window for every current screen and update frames
        for screen in screens {
            let window = ensureWindow(for: screen)
            window.setFrame(screen.frame, display: true)
            window.setFrameAutosaveName("") // ensure no autosave interferes

            if isShowing && !hasFinished {
                let remaining = max(0, Int(((self.endDate) ?? Date()).timeIntervalSinceNow.rounded()))
                window.contentView = makeOverlayView(remaining: remaining)
                window.ignoresMouseEvents = false
                window.makeKeyAndOrderFront(nil)
            }
        }
        // Remove windows for displays that are gone
        removeWindowsForDisconnectedDisplays()
    }
    
    @objc private func _didWakeNotification(_ note: Notification) {
        handleDidWake()
    }

    @objc private func _willSleepNotification(_ note: Notification) {
        handleWillSleep()
    }

    @discardableResult
    private func ensureWindow(for screen: NSScreen) -> BorderlessWindow {
        let displayID = Self.displayID(for: screen)
        if let existing = overlayWindows[displayID] {
            // Ensure frame in case of changes
            existing.setFrame(screen.frame, display: true)
            return existing
        }

        let w = BorderlessWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ignoresMouseEvents = false
        w.level = .screenSaver
        w.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .auxiliary,
            .ignoresCycle
        ]
        w.isReleasedWhenClosed = false

        overlayWindows[displayID] = w
        return w
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return screen.deviceDescription[key] as? CGDirectDisplayID ?? 0
    }

    private func removeWindowsForDisconnectedDisplays() {
        let currentIDs: Set<CGDirectDisplayID> = Set(NSScreen.screens.map { Self.displayID(for: $0) })
        let existingIDs = Set(overlayWindows.keys)
        let removed = existingIDs.subtracting(currentIDs)
        for id in removed {
            if let w = overlayWindows[id] {
                // Keep window alive? We can safely close and drop to avoid leaks.
                w.orderOut(nil)
            }
            overlayWindows.removeValue(forKey: id)
        }
    }
    
    /// Force-destroy all runtime windows and reset internal state.
    /// Useful for clearing leftover windows if the manager was recreated or views were remounted.
    public func clearRuntimeCaches() {
        // Ensure we are not blocking inputs anymore
        stopBlockingInput()
        // Tear down all overlay windows completely
        for (_, window) in overlayWindows {
            window.ignoresMouseEvents = true
            // Remove any SwiftUI content to stop rendering
            window.contentView = nil
            // Take out of any ordering and then close to release resources
            window.orderOut(nil)
            window.close()
        }

        // Drop references so they can be deallocated
        overlayWindows.removeAll()
        
        endDate = nil

        // Reset state flags
        isShowing = false
        hasFinished = true
        lastDuration = 0
    }
    
    /// Reloads the overlay state, refreshing windows and input blocking according to current endDate and state.
    public func reloadOverlayState() {
        if !isShowing || (overlayWindows.isEmpty && endDate == nil) {
            removeWindowsForDisconnectedDisplays()
            return
        }
        
        let remaining = max(0, Int((endDate ?? Date()).timeIntervalSinceNow.rounded()))
        
        if remaining <= 0 {
            applyFinishedStateToOverlayWindows()
            return
        }
        
        hasFinished = false
        
        let screens = NSScreen.screens
        
        for screen in screens {
            let window = ensureWindow(for: screen)
            window.setFrame(screen.frame, display: true)
            window.ignoresMouseEvents = false
            window.contentView = makeOverlayView(remaining: remaining)
            window.makeKeyAndOrderFront(nil)
        }
        
        stopBlockingInput()
        startBlockingInput()
        
        removeWindowsForDisconnectedDisplays()
    }
    
    fileprivate func handleWillSleep() {
        // Currently no action on will sleep
    }
    
    fileprivate func handleDidWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.reloadOverlayState()
        }
    }

    private func makeOverlayView(remaining: Int) -> NSHostingView<AnyView> {
        let configuration = activeConfiguration.with(duration: remaining)
        let view = LockOverlayView(configuration: configuration) { [weak self] in
            DispatchQueue.main.async {
                self?.applyFinishedStateToOverlayWindows()
            }
        }
        .environmentObject(blurManager ?? BlurOverlayManager())

        return NSHostingView(rootView: AnyView(view))
    }

}

