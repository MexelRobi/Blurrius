import Cocoa
import SwiftUI
import SkyLightWindow

/// Manages a persistent overlay window on all connected displays. The windows are created once and reused.
/// After the countdown finishes, the SwiftUI content is cleared and mouse events are let through.
final class LockOverlayManager {
    private var overlayWindows: [CGDirectDisplayID: BorderlessWindow] = [:]
    private var isShowing: Bool = false
    private var lastDuration: Int = 0

    init() {
        // Observe screen parameter changes (resolution, arrangement, main screen changes)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Show (or update) the overlay on all connected screens. Reuses existing windows.
    /// - Parameter duration: countdown in seconds to show the overlay content.
    func show(duration: Int) {
        let screens = NSScreen.screens
        isShowing = true
        lastDuration = duration
        // Ensure a window exists and is sized for every screen
        for screen in screens {
            let displayID = Self.displayID(for: screen)
            let window = ensureWindow(for: screen)

            // Mount the SwiftUI view. It will show/hide its content internally.
            window.contentView = NSHostingView(rootView: LockOverlayView(duration: duration) { [weak self] in
                DispatchQueue.main.async {
                    // When finished, allow mouse events to pass through but keep the view mounted
                    self?.overlayWindows[displayID]?.ignoresMouseEvents = true
                }
            })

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
        for (_, window) in overlayWindows {
            window.ignoresMouseEvents = true
        }
    }

    // MARK: - Private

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

    @objc private func handleScreenParametersChanged() {
        let screens = NSScreen.screens
        // Ensure a window for every current screen and update frames
        for screen in screens {
            let displayID = Self.displayID(for: screen)
            let window = ensureWindow(for: screen)
            window.setFrame(screen.frame, display: true)
            window.setFrameAutosaveName("") // ensure no autosave interferes

            if isShowing {
                // Mount content and show if currently showing
                window.contentView = NSHostingView(rootView: LockOverlayView(duration: lastDuration) { [weak self] in
                    DispatchQueue.main.async {
                        self?.overlayWindows[displayID]?.ignoresMouseEvents = true
                    }
                })
                window.ignoresMouseEvents = false
                window.makeKeyAndOrderFront(nil)
            }
        }
        // Remove windows for displays that are gone
        removeWindowsForDisconnectedDisplays()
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
}

