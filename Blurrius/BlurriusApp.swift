import SwiftUI
import MRPKGUpdater
import AppKit
@preconcurrency import ApplicationServices
import Cocoa
@preconcurrency import Combine

// MARK: MARK: - Globals
private var globalOverlayManager: BlurOverlayManager?

// MARK: MARK: - C API

@_cdecl("BlurriusRestoreSystemUI")
public func BlurriusRestoreSystemUI() {
    globalOverlayManager?.restoreOriginalSystemUIState()
}

// MARK: MARK: - App Entry

@main
struct BlurriusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    // MARK: MARK: Scene
    var body: some Scene {
        Settings {
            Text("Blurrius is running in the menu bar.")
                .frame(minWidth: 300, minHeight: 100)
        }
    }
}


// MARK: MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate {
    // MARK: MARK: Properties
    var statusItem: NSStatusItem!
    let LockoverlayManager = LockOverlayManager.shared
    let overlayManager = BlurOverlayManager()
    var hotkeyManager: GlobalHotkeyManager!
    let accessibilityManager = AccessibilityManager()
    @AppStorage("autoCheckUpdates") var autoCheckUpdates: Bool = true

    private var isCheckingForUpdates = false
    private var lastAlertedVersion: String?

    var panelWindow: NSWindow?
    var hostingController: NSHostingController<BlurSettingsMenu>?
    private var suppressNextPanelOpenUntil: Date?

    // MARK: MARK: Lifecycle
    func applicationDidFinishLaunching(_ notification: Notification) {
        overlayManager.restoreOriginalSystemUIState()
        NSApp.mainMenu = NSMenu()
        
        NotificationCenter.default.addObserver(forName: .MRPKGUpdaterDidFinishInstall, object: MRPKGUpdater.shared, queue: .main) { notification in
            if let success = notification.userInfo?["success"] as? Bool {
                if success {
                    self.overlayManager.restoreOriginalSystemUIState()
                    MRPKGUpdater.shared.relaunchApp()
                } else {
                    let alert = NSAlert()
                    alert.messageText = NSLocalizedString("Update Aborted", comment: "Update aborted title")
                    alert.informativeText = NSLocalizedString("The update process was canceled or failed.", comment: "Update aborted description")
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: NSLocalizedString("OK", comment: "OK button"))
                    alert.runModal()
                }
            }
        }
        
        NotificationCenter.default.addObserver(forName: .MRPKGUpdaterDidFinishInstall, object: nil, queue: .main) { notification in
            if let success = notification.userInfo?["success"] as? Bool {
                print("Update Installation finished: \(success ? "Success" : "Failed")")
            }
        }
        
        startHourlyUpdateLoop()

        // MARK: Check if Accessibility is allowed
        do {
            try AccessibilityManager.checkAccessibilityPermission()
            // MARK: All good → register hotkey
            hotkeyManager = GlobalHotkeyManager(manager: overlayManager)
            
        } catch {
            // MARK: Not allowed → show prompt
            AccessibilityManager.requestAccessibilityPermission()
            print("Please allow Accessibility for Blurrius so the global hotkey works.")
        }

        // MARK: Menu bar setup
        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.squareLength
        )

        if let button = statusItem.button {
            button.image = NSImage(named: "blurrius.logo")
            button.image?.isTemplate = true
            button.image?.size = NSSize(width: 16, height: 16)
            button.action = #selector(togglePanel)
            button.target = self
        }

        // MARK: Optional: respond to permission changes
        accessibilityManager.onPermissionChange = { [weak self] in
            guard let self else { return }
            if (try? AccessibilityManager.checkAccessibilityPermission()) != nil {
                if self.hotkeyManager == nil {
                    self.hotkeyManager = GlobalHotkeyManager(manager: self.overlayManager)
                    print("Accessibility granted – hotkey registered")
                    // MARK: Relaunch app after Accessibility permission is granted
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        self.overlayManager.restoreOriginalSystemUIState()
                        MRPKGUpdater.shared.relaunchApp()
                    }
                }
            } else {
                print("Accessibility revoked – hotkey disabled")
                self.hotkeyManager = nil
            }
        }
        
        LockoverlayManager.blurManager = overlayManager
        globalOverlayManager = overlayManager
        atexit(BlurriusRestoreSystemUI)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let action = FocusModeURLParser.parse(url: url) else { continue }
            switch action {
            case .hide:
                LockoverlayManager.hide()
            case .show(let configuration):
                guard !LockoverlayManager.isFocusActive else {
                    print("Ignored focus URL while a focus session is already active: \(url.absoluteString)")
                    continue
                }
                LockoverlayManager.show(configuration: configuration)
            }
        }
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        overlayManager.restoreOriginalSystemUIState()
    }
    
    // MARK: MARK: Updates
    func startHourlyUpdateLoop() {
        func scheduleNext() {
            // MARK: Avoid overlapping checks
            if self.isCheckingForUpdates { return }
            // MARK: Prüfe nur, wenn Auto-Update aktiviert ist
            if self.autoCheckUpdates {
                self.checkForUpdates()
            }
            // MARK: 1 Stunde später erneut planen
            DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + 3600) {
                scheduleNext()
            }
        }
        
        // MARK: Erste Ausführung sofort oder verzögert starten
        scheduleNext()
    }
    
    private func checkForUpdates() {
        // MARK: Prevent concurrent checks
        if isCheckingForUpdates { return }
        isCheckingForUpdates = true
        
        let githubUser = "MexelRobi"   // MARK: GitHub username
        let githubRepo = "Blurrius"   // MARK: GitHub repository

        MRPKGUpdater.shared.checkGitHubPkgRelease(user: githubUser, repo: githubRepo) { available, version, downloadURL in
            defer { self.isCheckingForUpdates = false }
            if available, let version = version, let downloadURL = downloadURL {
                // MARK: If we've already alerted for this version, skip to avoid duplicate alerts
                if self.lastAlertedVersion == version {
                    print("Update \(version) already handled; skipping duplicate alert.")
                    return
                }
                print("New version available: \(version)")
                self.lastAlertedVersion = version
                // MARK: Show dialog, download, and install
                MRPKGUpdater.shared.downloadAndInstallUpdate(downloadURL: downloadURL)
            } else {
                print("No new pkg release available")
            }
        }
    }
    
    // MARK: MARK: Panel Handling

    @objc private func togglePanel() {
        if panelWindow == nil || panelWindow?.isVisible == false {
            if let suppressUntil = suppressNextPanelOpenUntil, Date() < suppressUntil {
                suppressNextPanelOpenUntil = nil
                return
            }
            suppressNextPanelOpenUntil = nil
            showPanel()
            overlayManager.settingsMenuReloadID = UUID()
            LockoverlayManager.clearRuntimeCaches()
        } else {
            closePanel()
        }
    }

    private func showPanel() {
        guard statusItem.button != nil else { return }

        let contentView = BlurSettingsMenu(manager: overlayManager)
        let hostingController = NSHostingController(rootView: contentView)

        // MARK: Create window if needed
        if panelWindow == nil {
            let style: BorderlessWindow.StyleMask = [.borderless]
            let window = BorderlessWindow(contentRect: .zero,
                                          styleMask: style,
                                          backing: .buffered,
                                          defer: false
            )
            
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .mainMenu
            window.hasShadow = false
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .auxiliary ,.ignoresCycle, .stationary ]
            window.contentView = hostingController.view
            panelWindow = window

            // MARK: Click outside to close
            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(handleAppDidResignActive),
                                                   name: NSApplication.didResignActiveNotification,
                                                   object: nil
            )
        } else {
            panelWindow?.makeKeyAndOrderFront(nil)
        }

        // MARK: Snap to right edge of the current screen
        if let window = panelWindow {
            if let screen = NSScreen.main {
                let frame = screen.frame
                let width: CGFloat = 400
                let margin: CGFloat = 80

                window.setFrame(
                    NSRect(
                        x: frame.maxX - (width - margin),
                        y: frame.minY,
                        width: width,
                        height: frame.height
                    ),
                    display: true
                )
            }
        }
        
        NSApp.activate(ignoringOtherApps: true)
        panelWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func handleAppDidResignActive() {
        if panelWindow?.isVisible == true {
            // Avoid immediate reopen when the same menu-bar click causes resign-active first.
            suppressNextPanelOpenUntil = Date().addingTimeInterval(0.35)
        }
        closePanel()
    }

    private func closePanel() {
        panelWindow?.orderOut(nil)
    }
    
}

