//
//  LockOverlayView.swift
//  Blurrius
//
//  Created by Giuseppe, Alfio, Tiziano Maugeri on 26.01.2026.
//

import SwiftUI
import SkyLightWindow
import Combine

struct LockOverlayView: View {
    @State private var remainingSeconds: Int
    @State private var showUnlockHint: Bool = false
    @State private var isFinished: Bool = false
    @State private var hasFinishedCallbackFired: Bool = false
    @State private var timer: Timer? = nil
    let onFinish: () -> Void
    
    @StateObject private var lockMonitor = LockStateMonitor.shared
    @State private var lockStateCancellable: AnyCancellable? = nil
    
    init(duration: Int, onFinish: @escaping () -> Void) {
        self._remainingSeconds = State(initialValue: duration)
        self.onFinish = onFinish
    }
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill")
                .font(.largeTitle)
                .foregroundColor(.white)
            
            Text("Bye Bye Mode")
                .font(.largeTitle)
                .foregroundColor(.white)
            
            if !isFinished {
                Text("\(remainingSeconds) Sekunden verbleibend")
                    .foregroundColor(.white)
                    .font(.title2)
            } else {
                Text("Zeit abgelaufen")
                    .foregroundColor(.white)
                    .font(.title2)

                if lockMonitor.isLocked {
                    Text("Bitte mit Touch ID oder Passwort entsperren")
                        .foregroundColor(.white.opacity(0.9))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .edgesIgnoringSafeArea(.all)
        .onAppear {
            // Avoid creating multiple timers if view re-appears
            if timer == nil {
                let newTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
                    if remainingSeconds > 0 {
                        remainingSeconds -= 1
                    } else {
                        isFinished = true
                        // If already unlocked, finish once
                        if !lockMonitor.isLocked {
                            if !hasFinishedCallbackFired {
                                hasFinishedCallbackFired = true
                                onFinish()
                            }
                            t.invalidate()
                            timer = nil
                        }
                    }
                }
                // Ensure timer runs on common run loop modes so it fires during UI interactions
                RunLoop.current.add(newTimer, forMode: .common)
                timer = newTimer
            }

            // Observe lock state changes: when finished and becomes unlocked, call onFinish once
            lockStateCancellable = lockMonitor.$isLocked
                .removeDuplicates()
                .sink { locked in
                    if isFinished && !locked && !hasFinishedCallbackFired {
                        hasFinishedCallbackFired = true
                        onFinish()
                        // Clean up timer if still running
                        timer?.invalidate()
                        timer = nil
                    }
                }
        }
        .onDisappear {
            timer?.invalidate()
            timer = nil
            lockStateCancellable?.cancel()
            lockStateCancellable = nil
        }
        .moveToSky()
    }
}

