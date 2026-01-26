import AppKit
final class GlobalHotkeyManager {
    private var monitor: Any?
    private let manager: BlurOverlayManager

    init(manager: BlurOverlayManager) {
        self.manager = manager
        register()
    }

    private func register() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // MARK: Cmd + Alt + B
            if flags == [.command, .option, .control], chars == "b" {
                if self.manager.isEnabled {
                    self.manager.disable()
                } else {
                    self.manager.enable()
                }
            }
        }
    }

    deinit {
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
