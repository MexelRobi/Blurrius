import Foundation
import AppKit

struct FocusModeOverlayConfiguration {
    static let maxDuration = 359_999

    let duration: Int
    let iconSystemName: String
    let title: String
    let message: String?
    let finishedText: String

    static let `default` = FocusModeOverlayConfiguration(
        duration: 60,
        iconSystemName: "lock.fill",
        title: "Focus Mode",
        message: nil,
        finishedText: "Time is up"
    )

    func with(duration: Int) -> FocusModeOverlayConfiguration {
        FocusModeOverlayConfiguration(
            duration: duration,
            iconSystemName: iconSystemName,
            title: title,
            message: message,
            finishedText: finishedText
        )
    }

    func normalized() -> FocusModeOverlayConfiguration {
        FocusModeOverlayConfiguration(
            duration: Self.clampDuration(duration),
            iconSystemName: Self.validatedIcon(iconSystemName),
            title: Self.normalizedText(title, fallback: Self.default.title),
            message: Self.optionalText(message),
            finishedText: Self.normalizedText(finishedText, fallback: Self.default.finishedText)
        )
    }

    private static func clampDuration(_ seconds: Int) -> Int {
        min(max(1, seconds), maxDuration)
    }

    private static func validatedIcon(_ symbolName: String) -> String {
        let trimmed = symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Self.default.iconSystemName }
        return NSImage(systemSymbolName: trimmed, accessibilityDescription: nil) != nil
            ? trimmed
            : Self.default.iconSystemName
    }

    private static func normalizedText(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }

    private static func optionalText(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

enum FocusModeURLParser {
    enum Action {
        case show(FocusModeOverlayConfiguration)
        case hide
    }

    static func parse(url: URL) -> Action? {
        guard let scheme = url.scheme?.lowercased(), scheme == "blurrius" else {
            return nil
        }

        let host = url.host?.lowercased() ?? ""
        let pathComponents = url.path
            .split(separator: "/")
            .map { $0.lowercased() }

        let isFocusRoute = host == "focus"
            || pathComponents.first == "focus"
            || (host == "off" && pathComponents.first == "focus")
            || (host == "disable" && pathComponents.first == "focus")

        guard isFocusRoute else {
            return nil
        }

        if shouldHide(host: host, pathComponents: pathComponents) {
            return .hide
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        let seconds = parseDuration(queryItems: queryItems)

        let icon = value(for: ["icon", "symbol", "sf"], queryItems: queryItems) ?? FocusModeOverlayConfiguration.default.iconSystemName
        let title = value(for: ["title"], queryItems: queryItems) ?? FocusModeOverlayConfiguration.default.title
        let message = value(for: ["message", "text", "subtitle"], queryItems: queryItems)
        let finishedText = value(for: ["finishedText", "doneText", "completeText"], queryItems: queryItems) ?? FocusModeOverlayConfiguration.default.finishedText

        return .show(FocusModeOverlayConfiguration(
            duration: seconds,
            iconSystemName: icon,
            title: title,
            message: message,
            finishedText: finishedText
        ).normalized())
    }

    private static func shouldHide(host: String, pathComponents: [String]) -> Bool {
        let hideTokens: Set<String> = ["off", "disable", "stop", "hide"]
        let pathSet = Set(pathComponents)

        if hideTokens.contains(host) {
            return true
        }

        if host == "focus", let second = pathComponents.dropFirst().first, hideTokens.contains(second) {
            return true
        }

        if host == "focus", let first = pathComponents.first, hideTokens.contains(first) {
            return true
        }

        if pathSet.contains("focus") && !hideTokens.isDisjoint(with: pathSet) {
            return true
        }

        return false
    }

    private static func value(for keys: [String], queryItems: [URLQueryItem]) -> String? {
        let loweredKeys = Set(keys.map { $0.lowercased() })
        for item in queryItems {
            let name = item.name.lowercased()
            guard loweredKeys.contains(name) else { continue }
            guard let value = item.value else {
                continue
            }
            if !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private static func parseDuration(queryItems: [URLQueryItem]) -> Int {
        if let direct = intValue(for: ["duration", "length", "seconds", "s"], queryItems: queryItems) {
            return min(max(direct, 1), FocusModeOverlayConfiguration.maxDuration)
        }

        let hoursValue = intValue(for: ["hours", "h"], queryItems: queryItems)
        let minutesValue = intValue(for: ["minutes", "m"], queryItems: queryItems)
        let secondsValue = intValue(for: ["seconds", "sec"], queryItems: queryItems)

        if hoursValue == nil && minutesValue == nil && secondsValue == nil {
            return FocusModeOverlayConfiguration.default.duration
        }

        let hours = max(0, hoursValue ?? 0)
        let minutes = max(0, minutesValue ?? 0)
        let seconds = max(0, secondsValue ?? 0)
        let total = (hours * 3600) + (minutes * 60) + seconds
        return min(max(total, 1), FocusModeOverlayConfiguration.maxDuration)
    }

    private static func intValue(for keys: [String], queryItems: [URLQueryItem]) -> Int? {
        guard let raw = value(for: keys, queryItems: queryItems) else { return nil }
        return Int(raw)
    }
}
