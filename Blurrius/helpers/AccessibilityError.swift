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
nonisolated final class AccessibilityManager {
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
    
}

