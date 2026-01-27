import Cocoa
import SwiftUI
import SkyLightWindow
import Quartz

class LockOverlayManager {
    private var overlayWindows: [CGDirectDisplayID: BorderlessWindow] = [:]
    
    func show(duration: Int) {
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            
            let window = overlayWindows[id] ?? {
                let w = BorderlessWindow(
                    contentRect: screen.frame,
                    styleMask: [.borderless, .closable],
                    backing: .buffered,
                    defer: false,
                    screen: screen
                )
                
                w.isOpaque = false
                w.backgroundColor = .clear
                w.ignoresMouseEvents = false   // damit overlay klickbar/blockierend ist
                w.level = .screenSaver
                w.collectionBehavior = [
                    .canJoinAllSpaces,
                    .stationary,
                    .auxiliary,
                    .ignoresCycle
                ]
                
                overlayWindows[id] = w
                return w
            }()
            
            // SwiftUI View setzen
            window.contentView = NSHostingView(
                rootView: LockOverlayView(duration: duration) { [weak self] in
                    self?.hide()
                }
            )
            
            window.makeKeyAndOrderFront(nil)
            window.setFrame(screen.frame, display: true)
        }
    }
    
    func hide() {
        for (_, window) in overlayWindows {
            window.orderOut(nil)
            window.contentView = nil
        }
        overlayWindows.removeAll()
    }
    
   
    
}



