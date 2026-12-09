//
//  LockOverlayView.swift
//  Blurrius
//
//  Created by Giuseppe, Alfio, Tiziano Maugeri on 26.01.2026.
//

import SwiftUI
import SkyLightWindow

struct LockOverlayView: View {
    @EnvironmentObject var manager: BlurOverlayManager
    // Countdown
    @State private var remainingSeconds: Int
    // Controls whether overlay content is shown; view itself always exists
    @State private var isActive: Bool = true

    let onFinish: () -> Void
    let iconSystemName: String
    let title: String
    let message: String?
    let finishedText: String

    // Timer
    @State private var timer: Timer? = nil
    @State private var finishedCallbackFired: Bool = false

    // Formats seconds to mm:ss (or h:mm:ss if >= 1 hour)
    private func formattedTime(from totalSeconds: Int) -> String {
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    init(configuration: FocusModeOverlayConfiguration, onFinish: @escaping () -> Void) {
        self._remainingSeconds = State(initialValue: configuration.duration)
        self.onFinish = onFinish
        self.iconSystemName = configuration.iconSystemName
        self.title = configuration.title
        self.message = configuration.message
        self.finishedText = configuration.finishedText
    }

    var body: some View {
        ZStack {
            if isActive {
                content
                    .transition(.opacity)
                    .onAppear(perform: start)
            } else {
                // Keep view alive but empty and pass-through-friendly
                Color.clear
                    .contentShape(Rectangle())
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Visible Content
    private var content: some View {
        VStack(spacing: 20) {
            Image(systemName: iconSystemName)
                .font(Font.system(size: 200, weight: .bold))
                .foregroundColor(.white)

            Text(title)
                .font(Font.system(size: 100, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            if let message {
                Text(message)
                    .font(.system(.title2, design: .rounded))
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 60)
            }

            if remainingSeconds > 0 {
                Text(formattedTime(from: remainingSeconds))
                    .font(.system(.largeTitle, design: .monospaced))
                    .foregroundColor(.white)
                
            } else {
                Text(finishedText)
                    .font(.system(.largeTitle, design: .monospaced))
                    .foregroundColor(.white)
                    
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            SettingsBackdropView(blurRadius: manager.blurStrength, saturation: manager.backdropSaturation, grainIntensity: manager.grainIntensity)
        }
        .moveToSky()
    }

    // MARK: - Logic
    private func start() {
        guard timer == nil else { return }
        if remainingSeconds <= 0 {
            finishOnce()
            return
        }
        let newTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if remainingSeconds > 0 {
                remainingSeconds -= 1
            } else {
                finishOnce()
            }
        }
        RunLoop.current.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func finishOnce() {
        guard !finishedCallbackFired else { return }
        finishedCallbackFired = true
        isActive = false // hide content, keep view instance alive
        onFinish()
        cleanup()
    }

    private func cleanup() {
        timer?.invalidate()
        timer = nil
    }
}

