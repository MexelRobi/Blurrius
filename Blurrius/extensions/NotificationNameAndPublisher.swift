import Foundation
import Combine

// MARK: MARK: - Notification.Name+Publisher

public extension Notification.Name {
    nonisolated var publisher: NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: self)
    }
}
