import Foundation
import Combine
import AppKit

@MainActor
final class LockStateMonitor: ObservableObject {
    static let shared = LockStateMonitor()

    @Published var isLocked: Bool = false

    init() {
        setupObservers()
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    private func setupObservers() {
        // macOS posts these distributed notifications on lock/unlock
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleScreenLocked),
            name: .init("com.apple.screenIsLocked"),
            object: nil
        )

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleScreenUnlocked),
            name: .init("com.apple.screenIsUnlocked"),
            object: nil
        )
    }

    @objc private func handleScreenLocked() {
        isLocked = true
    }

    @objc private func handleScreenUnlocked() {
        isLocked = false
    }
}
