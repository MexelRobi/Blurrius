// MARK:
// MARK:  AccessibilityError.swift
// MARK:  Blurrius
// MARK:
// MARK:  Created by Giuseppe, Alfio, Tiziano Maugeri on 26.12.2025.
// MARK:

import Foundation
@preconcurrency import ApplicationServices
import Cocoa
@preconcurrency import Combine

// MARK: MARK: - AccessibilityManager & Error

// MARK: MARK: Error
private enum AccessibilityError: Error, LocalizedError {
    case accessibilityPermissionNotGranted
    var errorDescription: String? {
        switch self  {
        case .accessibilityPermissionNotGranted:
            "accessibilityPermissionNotGranted"
        }
    }
}

// MARK: MARK: Manager
nonisolated final class AccessibilityManager: @unchecked Sendable {
    // MARK: MARK: Callbacks
    var onPermissionChange: (() -> Void)?

    // MARK: MARK: Permission Checks
    static func checkAccessibilityPermission() throws {
        try self.requestPermissionHelper(displayPrompt: false)
    }

    static func requestAccessibilityPermission() {
        try? self.requestPermissionHelper(displayPrompt: true)
    }

    private static func requestPermissionHelper(displayPrompt: Bool) throws {
        let options: NSDictionary = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: displayPrompt
        ]

        let accessEnabled = AXIsProcessTrustedWithOptions(options)

        if !accessEnabled {
            throw AccessibilityError.accessibilityPermissionNotGranted
        }
    }

    // MARK: MARK: Combine
    private var cancellable: AnyCancellable?
    private var trustCheckTimer: Timer?
    private var lastTrusted: Bool?

    init() {
        self.cancellable = NSWorkspace
            .accessibilityDisplayOptionsDidChangeNotification.publisher.receive(
                on: DispatchQueue.main
            ).sink { _ in
                self.onPermissionChange?()
            }
    }

    deinit {
        self.cancellable?.cancel()
        self.cancellable = nil
    }

    func startMonitoringTrustChanges() {
        trustCheckTimer?.invalidate()
        trustCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
            let trusted = AXIsProcessTrustedWithOptions(options)
            if trusted != self.lastTrusted {
                self.lastTrusted = trusted
                DispatchQueue.main.async {
                    self.onPermissionChange?()
                }
            }
        }
        if let timer = trustCheckTimer { RunLoop.main.add(timer, forMode: .common) }
    }

    func stopMonitoringTrustChanges() {
        trustCheckTimer?.invalidate()
        trustCheckTimer = nil
    }
    
}

