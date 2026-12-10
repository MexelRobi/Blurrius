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

private struct SettingsSectionHeader<Trailing: View>: View {
    let icon: String
    let title: String
    private let trailing: Trailing

    init(icon: String, title: String, @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .imageScale(.large)
                    .bold()
                    .frame(width: 30, height: 30)
                Text(title)
                    .font(.headline)
                Spacer(minLength: 0)
                trailing
            }
            Divider()
                .padding(.top, 8)
        }
    }
}

private extension SettingsSectionHeader where Trailing == EmptyView {
    init(icon: String, title: String) {
        self.init(icon: icon, title: title) { EmptyView() }
    }
}

private struct SettingsAddButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .bold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.secondary.opacity(0.18)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsRemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct DockSelectionRow: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.35))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(isSelected ? 0.12 : 0.04))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct AppGroupsCard: View {
    @ObservedObject var manager: BlurOverlayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsSectionHeader(icon: "person.3.fill", title: "App Groups") {
                SettingsAddButton {
                    manager.createAppGroup(name: "New Group")
                }
            }

            ForEach($manager.appGroups) { $group in
                VStack(alignment: .leading, spacing: 8) {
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
                            SettingsRemoveButton {
                                manager.removeApp(bundleID: bundleID, from: group.id)
                            }
                        }
                        .padding(.vertical, 2)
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
                        HStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.secondary.opacity(0.18)))
                            Text("Add App")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.05)))
            }
        }
        .cardStyle(cornerRadius: 30)
    }
}

struct SettingsBackdropView: NSViewRepresentable {
    let blurRadius: CGFloat
    let saturation: CGFloat
    let grainIntensity: CGFloat

    private let tintLayerName = "settingsBackdropTint"
    private let grainLayerName = "settingsBackdropGrain"

    func makeNSView(context: Context) -> CustomBackdropView {
        let view = CustomBackdropView(frame: .zero)
        view.blurStrength = blurRadius
        view.saturationAmount = saturation
        syncLayers(on: view)
        return view
    }

    func updateNSView(_ view: CustomBackdropView, context: Context) {
        view.blurStrength = blurRadius
        view.saturationAmount = saturation
        syncLayers(on: view)
    }

    private func syncLayers(on view: CustomBackdropView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 1. Tint Layer
        let tintLayer = view.layer?.sublayers?.first(where: { $0.name == tintLayerName }) ?? {
            let l = CALayer()
            l.name = tintLayerName
            l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            view.layer?.addSublayer(l)
            return l
        }()
        tintLayer.frame = view.bounds
        // tintLayer.backgroundColor = NSColor.black.withAlphaComponent(0.62).cgColor

        // 2. Grain Layer
        if grainIntensity > 0 {
            let grainLayer = view.layer?.sublayers?.first(where: { $0.name == grainLayerName }) ?? {
                guard let img = NSImage(named: "grain"),
                      let cgImage = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    return nil
                }
                let l = GrainPatternLayer(grainImage: cgImage, seed: 42)
                l.name = grainLayerName
                l.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
                l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
                view.layer?.addSublayer(l)
                return l
            }()
            grainLayer?.frame = view.bounds
            grainLayer?.opacity = Float(grainIntensity)
        } else {
            view.layer?.sublayers?.first(where: { $0.name == grainLayerName })?.removeFromSuperlayer()
        }

        CATransaction.commit()
    }
}



// MARK: - BlurSettingsMenu
struct BlurSettingsMenu: View {
    // MARK: Properties
    @ObservedObject var manager: BlurOverlayManager
    @AppStorage("autoCheckUpdates") private var autoCheckUpdates: Bool = true
    @State private var isChecking = false
    
    let presetColors: [NSColor] = [
        .systemBlue,
        .systemPurple,
        .systemPink,
        .systemRed,
        .systemOrange,
        .systemYellow,
        .systemGreen,
        .systemGray,
        .black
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
    
    // MARK: Body
    var body: some View {
        ScrollView {
            if !isAXTrusted {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.yellow)
                    Text("Accessibility Permission Required")
                        .font(.headline)
                    Text("Grant Accessibility permission to enable window tracking and global hotkeys.")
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
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                
                
                .cornerRadius(16)
                
            } else {
                
                
                VStack(alignment: .leading, spacing: 8) {
                    
                    VStack(alignment: .leading, spacing: 8) {
                        
                        // MARK: Top Controls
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
                        
                        // MARK: Current App Toggle
                        CurrentAppToggle(manager: manager)
                            .padding(10)
                            .padding(.horizontal)
                            .frame(height: 50)
                            .cardStyle(cornerRadius: 50, padding: 0)
                        
                        // MARK: Sliders & Colors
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
                                    
                                    Slider(value: $manager.blurStrength, in: 2...80) { editing in
                                        manager.setSettingsPreviewing(editing)
                                    }
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    HoverResetValueLabel(value: "\(Int(manager.blurStrength)) px") {
                                        manager.blurStrength = 40
                                        manager.pulseSettingsPreview()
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
                                Slider(value: $manager.backdropSaturation, in: 0...2) { editing in
                                    manager.setSettingsPreviewing(editing)
                                }
                                    .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                HoverResetValueLabel(value: String(format: "%.2f×", Double(manager.backdropSaturation))) {
                                    manager.backdropSaturation = 1.0
                                    manager.pulseSettingsPreview()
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
                                        
                                        Slider(value: Binding(
                                            get: { opacity },
                                            set: { newValue in
                                                opacity = newValue
                                                manager.overlayColor = manager.overlayColor.withAlphaComponent(CGFloat(newValue))
                                                manager.updateOverlays()
                                            }
                                        ), in: 0...0.75) { editing in
                                            manager.setSettingsPreviewing(editing)
                                        }
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        HoverResetValueLabel(value: String(format: "%.3f", opacity)) {
                                            opacity = 0.001
                                            manager.overlayColor = manager.overlayColor.withAlphaComponent(0.001)
                                            manager.updateOverlays()
                                            manager.pulseSettingsPreview()
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                                            isColorSettingsExpanded = true
                                        }
                                    }
                                } else {
                                    Divider()
                                        .padding(.vertical)
                                    VStack(alignment: .leading, spacing: 12) {
                                        HStack {
                                            Button(action: {
                                                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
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
                                                            manager.pulseSettingsPreview()
                                                            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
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
                                    ), in: 0...0.1) { editing in
                                        manager.setSettingsPreviewing(editing)
                                    }
                                    .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    HoverResetValueLabel(value: String(format: "%.2f", Double(manager.grainIntensity))) {
                                        manager.grainIntensity = 0.0
                                        manager.pulseSettingsPreview()
                                    }
                                }
                            }

                            Toggle(isOn: Binding(
                                get: { manager.isAmbientModeEnabled },
                                set: { isEnabled in
                                    manager.isAmbientModeEnabled = isEnabled
                                    manager.pulseSettingsPreview()
                                }
                            )) {
                                HStack(spacing: 13) {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "sparkles")
                                                .imageScale(.large)
                                                .bold()
                                                .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        )
                                    Text("Ambient Mode")
                                        .font(.headline)
                                        .frame(width: 90, alignment: .leading)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            if manager.isAmbientModeEnabled {
                                HStack(spacing: 13) {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 30, height: 30)
                                        .background(
                                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                .imageScale(.large)
                                                .bold()
                                                .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        )
                                    Text("Spread")
                                        .font(.headline)
                                        .frame(width: 90, alignment: .leading)
                                    Slider(value: $manager.ambientSpread, in: 120...700) { editing in
                                        manager.setSettingsPreviewing(editing)
                                    }
                                        .foregroundStyle(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                        .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    HoverResetValueLabel(value: "\(Int(manager.ambientSpread)) px") {
                                        manager.ambientSpread = 320
                                        manager.pulseSettingsPreview()
                                    }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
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
                    
                    
                    // MARK: More Settings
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
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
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
                                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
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
                                SettingsSectionHeader(icon: "person.fill", title: "General")
                                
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
                                .controlSize(.small)
                            }
                            .cardStyle(cornerRadius: 30)
                            
                            // MARK: Ignored Apps
                            VStack(alignment: .leading, spacing: 8) {
                                SettingsSectionHeader(icon: "app.dashed", title: "Ignored Apps") {
                                    SettingsAddButton {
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
                                    }
                                }
                                
                                ForEach(manager.ignoredApps, id: \.self) { bundleID in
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
                                            // Show the bundle identifier if the app cannot be found.
                                            Text(bundleID)
                                        }
                                        Spacer()
                                        SettingsRemoveButton {
                                            if let index = manager.ignoredApps.firstIndex(of: bundleID) {
                                                manager.ignoredApps.remove(at: index)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .cardStyle(cornerRadius: 30)

                            AppGroupsCard(manager: manager)
                            
                            if !isDockSettingsExpanded {
                                VStack(alignment: .leading) {
                                    SettingsSectionHeader(icon: "menubar.dock.rectangle", title: "Dock Settings") {
                                        Image(systemName: "chevron.right")
                                            .bold()
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                                            isDockSettingsExpanded = true
                                        }
                                    }
                                    .cardStyle(cornerRadius: 30)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 12) {
                                    // MARK: Back header
                                    SettingsSectionHeader(icon: "menubar.dock.rectangle", title: "Dock Settings") {
                                        Image(systemName: "chevron.down")
                                            .bold()
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                                            isDockSettingsExpanded = false
                                        }
                                    }
                                    
                                    // MARK: Dock behavior selection
                                    VStack(alignment: .leading, spacing: 8) {
                                        DockSelectionRow(
                                            title: "Don't hide anything",
                                            isSelected: !manager.appHidesDock && !manager.appHidesMenuBar
                                        ) {
                                            manager.appHidesDock = false
                                            manager.appHidesMenuBar = false
                                        }
                                        DockSelectionRow(
                                            title: "Hide Dock",
                                            isSelected: manager.appHidesDock && !manager.appHidesMenuBar
                                        ) {
                                            manager.appHidesDock = true
                                            manager.appHidesMenuBar = false
                                        }
                                        DockSelectionRow(
                                            title: "Hide Menu Bar",
                                            isSelected: !manager.appHidesDock && manager.appHidesMenuBar
                                        ) {
                                            manager.appHidesDock = false
                                            manager.appHidesMenuBar = true
                                        }
                                        DockSelectionRow(
                                            title: "Hide both",
                                            isSelected: manager.appHidesDock && manager.appHidesMenuBar
                                        ) {
                                            manager.appHidesDock = true
                                            manager.appHidesMenuBar = true
                                        }
                                    }
                                    .animation(.easeInOut, value: manager.appHidesDock || manager.appHidesMenuBar)
                                }
                                .cardStyle(cornerRadius: 30)
                            }
                            
                            // MARK: Flashlight
                            VStack(alignment: .leading, spacing: 10) {
                                SettingsSectionHeader(icon: "flashlight.on.fill", title: "Flashlight") {
                                    Toggle("On", isOn: $manager.isFlashlightEnabled)
                                        .toggleStyle(.switch)
                                        .controlSize(.small)
                                }
                                // Radius slider (always visible)
                                HStack(spacing: 13) {
                                    Image(systemName: "circle.dashed")
                                        .imageScale(.large)
                                        .bold()
                                        .frame(width: 30, height: 30)
                                    
                                    Text("Radius")
                                        .font(.headline)
                                        .frame(width: 90, alignment: .leading)
                                    
                                    Slider(value: Binding(
                                        get: { Double(manager.flashlightRadius) },
                                        set: { manager.flashlightRadius = CGFloat($0); manager.updateOverlays() }
                                    ), in: 60...300)
                                    .tint(Color(nsColor: manager.overlayColor.withAlphaComponent(1.0)))
                                    HoverResetValueLabel(value: "\(Int(manager.flashlightRadius)) px") {
                                        manager.flashlightRadius = 120
                                        manager.pulseSettingsPreview()
                                    }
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
                                SettingsSectionHeader(icon: "arrow.triangle.2.circlepath", title: "Updates") {
                                    Text("Version \(MRPKGUpdater.shared.currentVersion())")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                HStack {
                                    Toggle("Auto-check for updates", isOn: $autoCheckUpdates)
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(.secondary)
                                .controlSize(.small)
                                .padding(.vertical, 6)
                                
                                    
                                    UpdateButton(isChecking: $isChecking)
                                    .frame(maxWidth: .infinity, alignment: .center)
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
            GeometryReader { proxy in
                let insetLeft: CGFloat = 36
                let insetRight: CGFloat = 12
                let corner: CGFloat = 24
                let rect = CGRect(
                    x: insetLeft,
                    y: 0,
                    width: max(0, proxy.size.width - insetLeft - insetRight),
                    height: proxy.size.height
                )

                SettingsBackdropView(blurRadius: 40, saturation: 1, grainIntensity: 0.00)
                    .mask(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .path(in: rect)
                            .fill(Color.white)
                            .blur(radius: 16)
                    )
            }
        }
    }
}
