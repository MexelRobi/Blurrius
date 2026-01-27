import Cocoa
import SwiftUI
import SkyLightWindow

/// Manages persistent overlay windows per display. Windows are created once and reused.
/// After the countdown finishes, the SwiftUI content is cleared and mouse events are let through.
final class LockOverlayManager {
    private var overlayWindows: [CGDirectDisplayID: BorderlessWindow] = [:]

    /// Show (or update) the overlay on all screens. Reuses existing windows.
    /// - Parameter duration: countdown in seconds to show the overlay content.
    func show(duration: Int) {
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { continue }

            let window: BorderlessWindow = overlayWindows[id] ?? {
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
                self.overlayWindows[id] = w
                return w
            }()

            // Ensure the window covers the current screen frame (in case of resolution/arrangement changes)
            window.setFrame(screen.frame, display: true)

            // Mount the SwiftUI view. It will show/hide its content internally.
            window.contentView = NSHostingView(rootView: LockOverlayView(duration: duration) { [weak window] in
                DispatchQueue.main.async {
                    // When finished, allow mouse events to pass through but keep the view mounted
                    window?.ignoresMouseEvents = true
                }
            })

            // While showing, make sure clicks are blocked and window is visible.
            window.ignoresMouseEvents = false
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// Clears the content but keeps windows alive for reuse. Also lets mouse events pass through.
    func hide() {
        for (_, window) in overlayWindows {
            window.ignoresMouseEvents = true
        }
        // Do NOT remove or orderOut windows; keep them for reuse as requested.
    }
}

