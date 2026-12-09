import SwiftUI
import MRPKGUpdater
import ServiceManagement
import UniformTypeIdentifiers

private struct HoverResetValueLabel: View {
    let value: String
    let onReset: () -> Void
    @State private var isHovering = false

    var body: some View {
        ZStack(alignment: .trailing) {
            Text(value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .opacity(isHovering ? 0 : 1)

            Button {
                withAnimation(.easeInOut(duration: 0.18), onReset)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Reset to default")
            .opacity(isHovering ? 1 : 0)
            .allowsHitTesting(isHovering)
        }
        .frame(width: 44, alignment: .trailing)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.easeInOut(duration: 0.18), value: isHovering)
    }
}

private struct AppGroupsCard: View {
    @ObservedObject var manager: BlurOverlayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(Color.clear)
                    .frame(width: 30, height: 30)
                    .background(
                        Image(systemName: "person.3.fill")
                            .imageScale(.large)
                            .bold()
                    )
                Text("App Groups")
                    .font(.headline)
                Spacer()
                Button {
                    manager.createAppGroup(name: "New Group")
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 24))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.gray.opacity(0.2)))
                }
                .buttonStyle(.plain)
            }

            ForEach($manager.appGroups) { $group in
                Divider()
                HStack {
                    TextField("Group name", text: $group.name)
                        .textFieldStyle(.plain)
                    Spacer()
                    Button {
                        manager.deleteAppGroup(id: group.id)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Delete group")
                }
                .padding(.vertical, 6)

                ForEach(group.bundleIDs, id: \.self) { bundleID in
                    HStack {
                        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                .resizable()
                                .frame(width: 24, height: 24)
                                .cornerRadius(4)
                            Text(Bundle(url: appURL)?.object(forInfoDictionaryKey: "CFBundleName") as? String ?? bundleID)
                                .lineLimit(1)
                        } else {
                            Text(bundleID)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            manager.removeApp(bundleID: bundleID, from: group.id)
                        } label: {
                            Image(systemName: "minus")
                                .foregroundStyle(.secondary)
                                .font(.system(size: 20))
                                .frame(width: 40, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }

                Button {
                    let groupID = group.id
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.applicationBundle]
                    panel.allowsMultipleSelection = true
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.begin { response in
                        guard response == .OK else { return }
                        for url in panel.urls {
                            if let bundleID = Bundle(url: url)?.bundleIdentifier {
                                manager.addApp(bundleID: bundleID, to: groupID)
                            }
                        }
                    }
                } label: {
                    Label("Add App", systemImage: "plus")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)
            }
        }
        .cardStyle(cornerRadius: 30)
    }
}

// MARK: MARK: - BlurSettingsMenu
struct BlurSettingsMenu: View {
    // MARK: MARK: Properties
    @ObservedObject var manager: BlurOverlayManager
    @AppStorage("autoCheckUpdates") private var autoCheckUpdates: Bool = true
    @State private var isChecking = false
    @State private var refresh = false
    
    let presetColors: [NSColor] = [
        .systemBlue,
        .systemPurple,
        .systemPink,
        .systemRed,
        .systemOrange,
        .systemYellow,
        .systemGreen,
        .systemGray,
        .black,
        .white
    ]
    
    @State private var isAXTrusted: Bool = false
    @State private var opacity: Double = 1.0
    @State private var loginRefresh = false
    @State private var isMoreSettingsExpanded: Bool = false
    @State private var isDockSettingsExpanded: Bool = false
    @State private var isColorSettingsExpanded: Bool = false
    private let accessibilityManager = AccessibilityManager()
    @State var settingsReloadID = UUID()
    @State private var lastAXTrusted: Bool? = nil
    
    
    private func refreshAXTrust() {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let trusted = AXIsProcessTrustedWithOptions(options)
        isAXTrusted = trusted
    }
    
    // MARK: MARK: Body
    var body: some View {
        ScrollView {
            if !isAXTrusted {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.yellow)
                    Text("No Permission")
                        .font(.headline)
                    Text("Allow Accessibility")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                    Button {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Text("Open System Settings")
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .buttonBorderShape(.capsule)
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                
                
                .cornerRadius(16)
                
            } else {
                
                
                VStack(alignment: .leading, spacing: 8) {
                    
                    VStack(alignment: .leading, spacing: 8) {
                        
                        // MARK: MARK: Top Controls
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 4) {
                                if manager.isEnabled {
                                    Text("Disable")
                                        .font(.headline)
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    Text("Or press ⌘⌥⌃B to toggle.")
                                        .font(.caption)
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                } else {
                                    Text("Enable")
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                    Text("Or press ⌘⌥⌃B to toggle.")
                                        .font(.caption)
                                        .foregroundStyle(.white)
                                }
                            }
                            Spacer()
                            // MARK: Quit power icon without label
                            Button(action: { NSApp.terminate(nil) }) {
                                Image(systemName: "power")
                                    .imageScale(.large)
                                    .padding(.horizontal)
                                    .foregroundStyle(Color(nsColor: manager.isEnabled ? manager.overlayColor.withAlphaComponent(1.0) : .white))
                                    .tint(Color(nsColor: manager.isEnabled ? manager.overlayColor.withAlphaComponent(1.0) : .white))
                            }
                            .buttonStyle(.plain)
                            .help("Quit")
                        }
                        .cardStyle(cornerRadius: 50)
                        .background {
                            Color(nsColor: manager.isEnabled ? .white : .clear).animation(.easeInOut(duration: 1), value: manager.isEnabled)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 50, style: .continuous))
                        .onTapGesture {
                            if manager.isTransitioning { return }
                            if manager.isEnabled {
                                if manager.isTransitioning { return }
                                manager.disable()
                            } else {
                                if manager.isTransitioning { return }
                                manager.enable()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 50, style: .continuous))
                        
                        // MARK: MARK: Current App Toggle
                        CurrentAppToggle(manager: manager)
                            .padding(10)
                            .padding(.horizontal)
                            .frame(height: 50)
                            .cardStyle(cornerRadius: 50, padding: 0)
                        
                        // MARK: MARK: Sliders & Colors
                        VStack(alignment: .leading, spacing: 12) {
                            
                            VStack(alignment: .leading) {
                                HStack(spacing: 13) {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "drop.fill")
                                                .imageScale(.large)
                                                .bold()
                                                .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        )
                                    
                                    Text("Blur")
                                        .font(.headline)
                                        .frame(width: 90, alignment: .leading)
                                    
                                    Slider(value: $manager.blurStrength, in: 2...80)
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    HoverResetValueLabel(value: "\(Int(manager.blurStrength)) px") {
                                        manager.blurStrength = 40
                                    }
                                }
                            }

                            HStack(spacing: 13) {
                                Circle()
                                    .fill(Color.clear)
                                    .frame(width: 30, height: 30)
                                    .background(
                                        Image(systemName: "circle.lefthalf.filled")
                                            .imageScale(.large)
                                            .bold()
                                            .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    )
                                Text("Saturation")
                                    .font(.headline)
                                    .frame(width: 90, alignment: .leading)
                                Slider(value: $manager.backdropSaturation, in: 0...2)
                                    .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                HoverResetValueLabel(value: String(format: "%.2f×", Double(manager.backdropSaturation))) {
                                    manager.backdropSaturation = 1.0
                                }
                            }
                            
                            VStack(alignment: .leading, spacing: 0) {
                                if !isColorSettingsExpanded {
                                    HStack(spacing: 13) {
                                        Circle()
                                            .fill(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                            .frame(width: 30, height: 30)
                                        
                                        Text("Color")
                                            .font(.headline)
                                            .frame(width: 90, alignment: .leading)
                                        
                                        Slider(value: $opacity, in: 0...0.75) { _ in
                                            manager.overlayColor = manager.overlayColor.withAlphaComponent(CGFloat(opacity))
                                            manager.updateOverlays()
                                        }
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        HoverResetValueLabel(value: String(format: "%.3f", opacity)) {
                                            opacity = 0.001
                                            manager.overlayColor = manager.overlayColor.withAlphaComponent(0.001)
                                            manager.updateOverlays()
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                            isColorSettingsExpanded = true
                                        }
                                    }
                                } else {
                                    Divider()
                                        .padding(.vertical)
                                    VStack(alignment: .leading, spacing: 12) {
                                        HStack {
                                            Button(action: {
                                                withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                                    isColorSettingsExpanded = false
                                                }
                                            }) {
                                                Image(systemName: "chevron.left")
                                                    .bold()
                                                Text("Back")
                                                    .bold()
                                            }
                                            .buttonStyle(.plain)
                                            Spacer()
                                        }
                                        
                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 9) {
                                                ForEach(presetColors, id: \.self) { color in
                                                    Circle()
                                                        .fill(Color(nsColor: color.withAlphaComponent(1.0)))
                                                        .frame(width: 20, height: 20)
                                                        .overlay {
                                                            Circle().strokeBorder(Color.secondary.opacity(0.3), lineWidth: 1)
                                                        }
                                                        .onTapGesture {
                                                            manager.overlayColor = color.withAlphaComponent(CGFloat(opacity))
                                                            manager.updateOverlays()
                                                            withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                                                isColorSettingsExpanded = false
                                                            }
                                                        }
                                                }
                                            }
                                            .padding(2)
                                        }
                                    }
                                    Divider()
                                        .padding(.vertical)
                                }
                            }
                            .padding(.vertical, !isColorSettingsExpanded ? 10 : 0)
                            
                            // MARK: Grain Intensity
                            VStack(alignment: .leading) {
                                HStack(spacing: 13) {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "water.waves")
                                                .imageScale(.large)
                                                .bold()
                                                .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        )
                                    
                                    Text("Grain")
                                        .font(.headline)
                                        .frame(width: 90, alignment: .leading)
                                    
                                    Slider(value: Binding(
                                        get: { manager.grainIntensity },
                                        set: { newValue in
                                            manager.grainIntensity = newValue
                                            manager.updateOverlays()
                                        }
                                    ), in: 0...0.1)
                                    .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    HoverResetValueLabel(value: String(format: "%.2f", Double(manager.grainIntensity))) {
                                        manager.grainIntensity = 0.0
                                    }
                                }
                            }
                        }
                        .cardStyle(cornerRadius: 30)
                        
                        FocusModeWidget()
                            .cardStyle(cornerRadius: 30)
                    }
                    .opacity(isMoreSettingsExpanded ? 0 : 1)
                    .allowsHitTesting(!isMoreSettingsExpanded)
                    .frame(height: isMoreSettingsExpanded ? 0 : nil)
                    .animation(.easeInOut(duration: 0.25), value: isMoreSettingsExpanded)
                    
                    
                    // MARK: MARK: More Settings
                    VStack(alignment: .leading, spacing: 12) {
                        
                        // Collapsed header container
                        HStack(spacing: 13) {
                            Circle()
                                .fill(Color.clear)
                                .frame(width: 30, height: 30)
                                .background(
                                    Image(systemName: "gear")
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        .imageScale(.large)
                                        .bold()
                                )
                            
                            Text("More Settings")
                                .font(.headline)
                            
                            Spacer()
                        }
                        .cardStyle(cornerRadius: 30)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                isMoreSettingsExpanded = true
                            }
                        }
                        .opacity(isMoreSettingsExpanded ? 0 : 1)
                        .allowsHitTesting(!isMoreSettingsExpanded)
                        .frame(height: isMoreSettingsExpanded ? 0 : nil)
                        
                        
                        // Expanded container
                        VStack(alignment: .leading, spacing: 12) {
                            
                            // MARK: Back Button
                            HStack {
                                Button(action: {
                                    withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                        isMoreSettingsExpanded = false
                                    }
                                }) {
                                    Image(systemName: "chevron.left")
                                        .bold()
                                    Text("Back")
                                        .bold()
                                }
                                .buttonStyle(.plain)
                                Spacer()
                            }
                            .cardStyle(cornerRadius: 30)
                            
                            // MARK: General Section
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 13) {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "person.fill")
                                                .imageScale(.large)
                                                .bold()
                                        )
                                    
                                    Text("General")
                                        .font(.headline)
                                    
                                }
                                .padding(.bottom)
                                Divider()
                                
                                Toggle("Start at Login", isOn: Binding(
                                    get: {
                                        _ = loginRefresh
                                        return SMAppService.mainApp.status == .enabled
                                    },
                                    set: { enabled in
                                        do {
                                            if enabled {
                                                try SMAppService.mainApp.register()
                                            } else {
                                                try SMAppService.mainApp.unregister()
                                            }
                                            loginRefresh.toggle()
                                        } catch {
                                            print("Start at Login failed:", error)
                                        }
                                    }
                                ))
                                .padding(.vertical)
                                .foregroundStyle(.secondary)
                                .controlSize(.mini)
                            }
                            .cardStyle(cornerRadius: 30)
                            
                            // MARK:ignored Apps
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "app.dashed")
                                                .imageScale(.large)
                                                .bold()
                                        )
                                    Text("Ignored Apps")
                                        .font(.headline)
                                    
                                    Spacer()
                                    Button(action: {
                                        let panel = NSOpenPanel()
                                        panel.allowedContentTypes = [.applicationBundle]
                                        panel.allowsMultipleSelection = true
                                        panel.canChooseDirectories = false
                                        panel.canChooseFiles = true
                                        panel.begin { response in
                                            if response == .OK {
                                                for url in panel.urls {
                                                    if let bundleID = Bundle(url: url)?.bundleIdentifier,
                                                       !manager.ignoredApps.contains(bundleID) {
                                                        manager.ignoredApps.append(bundleID)
                                                    }
                                                }
                                            }
                                        }
                                    }) {
                                        Image(systemName: "plus")
                                            .foregroundStyle(.secondary)
                                            .font(.system(size: 24)) // MARK: Icon größer machen
                                            .frame(width: 40, height: 40) // MARK: Klickbereich größer
                                            .background(Circle().fill(Color.gray.opacity(0.2)))
                                    }
                                }
                                
                                ForEach(manager.ignoredApps, id: \.self) { bundleID in
                                    Divider()
                                    HStack {
                                        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                                            // MARK: App Icon
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                                .resizable()
                                                .frame(width: 24, height: 24)
                                                .cornerRadius(4)
                                            
                                            // MARK: App Name
                                            let appName = Bundle(url: appURL)?.object(forInfoDictionaryKey: "CFBundleName") as? String ?? bundleID
                                            Text(appName)
                                                .lineLimit(1)
                                        } else {
                                            // MARK: Fallback wenn App nicht gefunden wird
                                            Text(bundleID)
                                        }
                                        Spacer()
                                        Button {
                                            if let index = manager.ignoredApps.firstIndex(of: bundleID) {
                                                manager.ignoredApps.remove(at: index)
                                            }
                                        } label: {
                                            Image(systemName: "minus")
                                                .foregroundStyle(.secondary)
                                                .font(.system(size: 20))
                                                .frame(width: 60, height: 60)
                                                .background(Rectangle().fill(.black.opacity(0.01)))
                                        }
                                        .frame(width: 20, height: 20)
                                        .contentShape(Rectangle())
                                    }
                                    .padding(.vertical)
                                }
                            }
                            .cardStyle(cornerRadius: 30)

                            AppGroupsCard(manager: manager)
                            
                            if !isDockSettingsExpanded {
                                VStack(alignment: .leading) {
                                    HStack(spacing: 13) {
                                        Circle()
                                            .fill(Color.clear)
                                            .frame(width: 30, height: 30)
                                            .background(
                                                Image(systemName: "menubar.dock.rectangle")
                                                    .imageScale(.large)
                                                    .bold()
                                            )
                                        
                                        Text("Dock Settings")
                                            .font(.headline)
                                        
                                        
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .bold()
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                            isDockSettingsExpanded = true
                                        }
                                    }
                                    .cardStyle(cornerRadius: 30)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 12) {
                                    // MARK: Back header
                                    HStack(spacing: 13) {
                                        Circle()
                                            .fill(Color.clear)
                                            .frame(width: 30, height: 30)
                                            .background(
                                                Image(systemName: "menubar.dock.rectangle")
                                                    .imageScale(.large)
                                                    .bold()
                                            )
                                        
                                        Text("Dock Settings")
                                            .font(.headline)
                                        
                                        
                                        Spacer()
                                        Image(systemName: "chevron.down")
                                            .bold()
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.bouncy(duration: 0.25, extraBounce: 0.1)) {
                                            isDockSettingsExpanded = false
                                        }
                                    }
                                    
                                    Divider()
                                    
                                    // MARK: Dock behavior selection
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text("Don't hide anything")
                                                .padding(8)
                                            Spacer()
                                            Image(systemName: "checkmark.seal.fill")
                                                .foregroundStyle(!manager.appHidesDock && !manager.appHidesMenuBar ? Color.green : Color.clear)
                                                .padding(8)
                                        }
                                        .contentShape(Rectangle())
                                        
                                        .background {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(style: StrokeStyle(lineWidth: 1, dash: [10, 5]), )
                                                .fill(!manager.appHidesDock && !manager.appHidesMenuBar ? .secondary : Color.clear)
                                        }
                                        .onTapGesture {
                                            manager.appHidesDock = false
                                            manager.appHidesMenuBar = false
                                        }
                                        HStack {
                                            Text("Hide dock")
                                                .padding(8)
                                            Spacer()
                                            Image(systemName: "checkmark.seal.fill")
                                                .foregroundStyle(manager.appHidesDock && !manager.appHidesMenuBar ? Color.green : Color.clear)
                                                .padding(8)
                                        }
                                        .contentShape(Rectangle())
                                        
                                        .background {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(style: StrokeStyle(lineWidth: 1, dash: [10, 5]), )
                                                .fill(manager.appHidesDock && !manager.appHidesMenuBar ? .secondary : Color.clear)
                                        }
                                        .onTapGesture {
                                            manager.appHidesDock = true
                                            manager.appHidesMenuBar = false
                                        }
                                        HStack {
                                            Text("Hide menubar")
                                                .padding(8)
                                            Spacer()
                                            Image(systemName: "checkmark.seal.fill")
                                                .foregroundStyle(!manager.appHidesDock && manager.appHidesMenuBar ? Color.green : Color.clear)
                                                .padding(8)
                                        }
                                        .contentShape(Rectangle())
                                        
                                        .background {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(style: StrokeStyle(lineWidth: 1, dash: [10, 5]), )
                                                .fill(!manager.appHidesDock && manager.appHidesMenuBar ? .secondary : Color.clear)
                                        }
                                        .onTapGesture {
                                            manager.appHidesDock = false
                                            manager.appHidesMenuBar = true
                                        }
                                        HStack {
                                            Text("Hide both")
                                                .padding(8)
                                            Spacer()
                                            Image(systemName: "checkmark.seal.fill")
                                                .foregroundStyle(manager.appHidesDock && manager.appHidesMenuBar ? Color.green : Color.clear)
                                                .padding(8)
                                        }
                                        .contentShape(Rectangle())
                                        
                                        .background {
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(style: StrokeStyle(lineWidth: 1, dash: [10, 5]), )
                                                .fill(manager.appHidesDock && manager.appHidesMenuBar ? .secondary : Color.clear)
                                        }
                                        .onTapGesture {
                                            manager.appHidesDock = true
                                            manager.appHidesMenuBar = true
                                        }
                                    }
                                    .animation(.easeInOut, value: manager.appHidesDock || manager.appHidesMenuBar)
                                }
                                .cardStyle(cornerRadius: 30)
                            }
                            
                            // MARK: Flashlight (Taschenlampe)
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 13) {
                                    
                                    Image(systemName: "flashlight.on.fill")
                                        .imageScale(.large)
                                        .bold()
                                    
                                    
                                    
                                    Text("Flashlight")
                                        .font(.headline)
                                    
                                    Spacer()
                                    Toggle("On", isOn: $manager.isFlashlightEnabled)
                                        .toggleStyle(.switch)
                                        .controlSize(.small)
                                }
                                .padding(.leading, 3)
                                // Radius slider (always visible)
                                HStack(spacing: 13) {
                                    Image(systemName: "circle.dashed")
                                        .imageScale(.large)
                                        .bold()
                                    
                                    Text("Radius")
                                        .font(.subheadline)
                                        .bold()
                                    
                                    
                                    Slider(value: Binding(
                                        get: { Double(manager.flashlightRadius) },
                                        set: { manager.flashlightRadius = CGFloat($0); manager.updateOverlays() }
                                    ), in: 60...300)
                                    .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                }
                                
                                // Info hint (English)
                                Text("Hold the Control key to activate the flashlight.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                
                            }
                            .animation(.easeInOut, value: manager.flashlightRadius)
                            .cardStyle(cornerRadius: 30)
                            
                            // MARK: Updates Section
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 13) {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "arrow.triangle.2.circlepath")
                                                .imageScale(.large)
                                                .bold()
                                        )
                                    
                                    Text("Updates")
                                        .font(.headline)
                                    Spacer()
                                    Text("Version: \(MRPKGUpdater.shared.currentVersion())")
                                        .font(.caption)
                                }
                                .padding(.bottom)
                                
                                Divider()
                                
                                
                                
                                HStack {
                                    Spacer()
                                    UpdateButton(isChecking: $isChecking)
                                    Toggle("Auto-check for updates", isOn: $autoCheckUpdates)
                                    Spacer()
                                }
                                .foregroundStyle(.secondary)
                                .controlSize(.mini)
                                .padding(.vertical)
                                
                                
                                
                            }
                            .cardStyle(cornerRadius: 30)
                            
                            
                            
                        }
                        .opacity(isMoreSettingsExpanded ? 1 : 0)
                        .allowsHitTesting(isMoreSettingsExpanded)
                        .frame(height: isMoreSettingsExpanded ? nil : 0)
                    }
                    .animation(.easeInOut(duration: 0.25), value: isMoreSettingsExpanded)
                    
                }
                .padding(.vertical, 4)
                .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                
                
                
                
            }
                
                
        }
        .id(manager.settingsMenuReloadID)
        .padding(8)
        .scrollIndicators(.never)
        .padding(.top, 40)
        .onAppear {
            self.settingsReloadID = UUID()
            let alpha = manager.overlayColor.cgColor.alpha
            opacity = Double(alpha)
            
            refreshAXTrust()
            self.lastAXTrusted = self.isAXTrusted
            accessibilityManager.onPermissionChange = {
                DispatchQueue.main.async {
                    let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
                    let newTrusted = AXIsProcessTrustedWithOptions(options)
                    // Only update state and reload ID when the trust value actually changes
                    if self.lastAXTrusted != newTrusted {
                        self.isAXTrusted = newTrusted
                        self.settingsReloadID = UUID()
                        self.lastAXTrusted = newTrusted
                    }
                }
            }
            accessibilityManager.startMonitoringTrustChanges()
        }
        .onDisappear {
            
            accessibilityManager.stopMonitoringTrustChanges()
            
        }
        .background {
            if #available(macOS 26.0, *) {
                GeometryReader { proxy in
                    // MARK: Individuelle Insets
                    let insetTop: CGFloat = 0
                    let insetBottom: CGFloat = 0
                    let insetLeft: CGFloat = 50
                    let insetRight: CGFloat = 20
                    let corner: CGFloat = 0 // MARK: Ecken, 0 = scharf
                    
                    let rect = CGRect(
                        x: insetLeft,
                        y: insetTop,
                        width: max(0, proxy.size.width - insetLeft - insetRight),
                        height: max(0, proxy.size.height - insetTop - insetBottom)
                    )
                    
                    ZStack {
                        
                        Rectangle()
                            .fill(.clear)
                            .glassEffect(.clear, in: Rectangle())
                            .blur(radius: 3)
                        Rectangle()
                            .fill(.black.opacity(0.5))
                            .blur(radius: 30)
                    }
                    .mask(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .path(in: rect)
                            .fill(Color.white)
                            .blur(radius: 30)
                    )
                }
            } else {
                GeometryReader { proxy in
                    // MARK: Individuelle Insets
                    let insetTop: CGFloat = 0
                    let insetBottom: CGFloat = 0
                    let insetLeft: CGFloat = 50
                    let insetRight: CGFloat = 20
                    let corner: CGFloat = 0 // MARK: Ecken, 0 = scharf
                    
                    let rect = CGRect(
                        x: insetLeft,
                        y: insetTop,
                        width: max(0, proxy.size.width - insetLeft - insetRight),
                        height: max(0, proxy.size.height - insetTop - insetBottom)
                    )
                    
                    ZStack {
                        
                        Rectangle()
                            .fill(.ultraThinMaterial)
                            .blur(radius: 3)
                        Rectangle()
                            .fill(.black.opacity(0.5))
                            .blur(radius: 30)
                    }
                    .mask(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .path(in: rect)
                            .fill(Color.white)
                            .blur(radius: 30)
                    )
                }
            }
        }
    }
}
