import SwiftUI
import AppKit

// MARK: MARK: - CurrentAppToggle
struct CurrentAppToggle: View {
    // MARK: MARK: Properties
    @ObservedObject var manager: BlurOverlayManager
    // MARK: Funktion: aktuelle App hinter Blurrius holen
    @State private var currentApp: NSRunningApplication?

    // MARK: MARK: Helpers
    private func updateCurrentApp() {
        let selfBundleID = Bundle.main.bundleIdentifier ?? ""
        
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
            currentApp = nil
            return
        }

        // MARK: Erste sichtbare App mit regular activationPolicy
        if let firstWindow = windowList.first(where: { window in
            guard
                let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                let app = NSRunningApplication(processIdentifier: pid)
            else { return false }

            let bundleID = app.bundleIdentifier ?? ""
            let alpha = window[kCGWindowAlpha as String] as? Double ?? 0
            return alpha > 0 &&
                   bundleID != selfBundleID &&
                   bundleID != "com.apple.finder" &&
                   app.activationPolicy == .regular
        }) {
            if let pid = firstWindow[kCGWindowOwnerPID as String] as? pid_t {
                currentApp = NSRunningApplication(processIdentifier: pid)
            }
        } else {
            currentApp = nil
        }
    }

    // MARK: MARK: Body
    var body: some View {
        VStack {
            if let app = currentApp {
                let bundleID = app.bundleIdentifier ?? ""
                let isIgnored = manager.ignoredApps.contains(bundleID)
                
                Button {
                    if isIgnored {
                        manager.ignoredApps.removeAll { $0 == bundleID }
                    } else {
                        manager.ignoredApps.append(bundleID)
                    }
                    updateCurrentApp()
                } label: {
                    HStack {
                        if let nsImage = app.icon {
                            Image(nsImage: nsImage)
                                .resizable()
                                .frame(width: 42, height: 42)
                        }
                        VStack(alignment: .leading) {
                            Text(isIgnored ? "Ignored" : "Ignore")
                                .bold()
                            Text(app.localizedName ?? "Unknown")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: isIgnored ? "minus" : "plus")
                            .controlSize(.extraLarge)
                    }
                    .animation(.easeInOut(duration: 0.25), value: isIgnored)
                }
            } else {
                Text("No other active app found.")
            }
        }
        .onAppear() {
            updateCurrentApp()
        }
    }
}
