import AppKit
import ApplicationServices

final class GlobalHotkeyManager {
    private var monitor: Any?
    private let manager: BlurOverlayManager
    private var permissionCheckTimer: Timer?

    init(manager: BlurOverlayManager) {
        self.manager = manager
        print("[GlobalHotkeyManager] init - starting permission flow")
        startPermissionFlow()
    }

    deinit {
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            print("[GlobalHotkeyManager] deinit - monitor removed")
        }
        monitor = nil
        permissionCheckTimer?.invalidate()
        print("[GlobalHotkeyManager] deinit - permission timer invalidated")
        permissionCheckTimer = nil
    }

    // MARK: - Permission Flow
    private func startPermissionFlow() {
        permissionCheckTimer?.invalidate()
        print("[GlobalHotkeyManager] startPermissionFlow - starting timer")
        permissionCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            print("[GlobalHotkeyManager] permission check: \(Self.hasAccessibilityPermission)")
            if Self.hasAccessibilityPermission {
                if self.monitor == nil {
                    print("[GlobalHotkeyManager] permission granted - registering global monitor")
                    self.register()
                } else {
                    // Already registered; do nothing
                }
            } else {
                print("[GlobalHotkeyManager] permission missing - unregistering monitor and disabling overlay if needed")
                self.unregisterIfNeeded()
                if self.manager.isEnabled {
                    self.manager.disable()
                }
            }
        }

        // Optionally prompt the user once at startup (commented out to avoid repeated prompts)
        // Self.promptForAccessibilityIfNeeded()
    }

    private func unregisterIfNeeded() {
        if let monitor = monitor {
            print("[GlobalHotkeyManager] unregisterIfNeeded - removing monitor")
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            print("[GlobalHotkeyManager] unregisterIfNeeded - monitor is now nil")
        }
    }

    // MARK: - Registration
    private func register() {
        // Only register when we truly have permission
        guard Self.hasAccessibilityPermission else {
            print("[GlobalHotkeyManager] register - missing permission, aborting registration")
            return
        }

        // Avoid duplicate registration
        if monitor != nil {
            print("[GlobalHotkeyManager] register - already registered, skipping")
            return
        }
        print("[GlobalHotkeyManager] register - adding global keyDown monitor")

        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return }

            // If permission got revoked while running, stop listening
            if !Self.hasAccessibilityPermission {
                print("[GlobalHotkeyManager] event - permission revoked during runtime, unregistering and disabling")
                self.unregisterIfNeeded()
                if self.manager.isEnabled {
                    self.manager.disable()
                }
                return
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // MARK: Cmd + Alt + Ctrl + B
            if flags == [.command, .option, .control], chars == "b" {
                if self.manager.isEnabled {
                    print("[GlobalHotkeyManager] hotkey pressed - disabling overlay")
                    self.manager.disable()
                } else {
                    print("[GlobalHotkeyManager] hotkey pressed - enabling overlay")
                    self.manager.enable()
                }
            }
        }
    }

    // MARK: - Accessibility Helpers
    private static var hasAccessibilityPermission: Bool {
        let trusted = AXIsProcessTrusted()
        print("[GlobalHotkeyManager] hasAccessibilityPermission -> \(trusted)")
        return trusted
    }

    private static func promptForAccessibilityIfNeeded() {
        // Shows the system prompt that directs the user to grant Accessibility permission.
        // Call this method from a user-initiated action or once at startup, not in a tight loop.
        print("[GlobalHotkeyManager] prompting for Accessibility permission")
        let options: CFDictionary = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        print("[GlobalHotkeyManager] prompt invoked")
    }
}
