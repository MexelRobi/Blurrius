//
//  ByeByeWidget.swift
//  Blurrius
//
//  Created by Giuseppe, Alfio, Tiziano Maugeri on 26.01.2026.
//


import SwiftUI
import Foundation

struct FocusModeWidget: View {
    
    // Countdown-Dauer in Sekunden
    @State private var duration: Int = 60

    @State private var hoursText: String = "00"
    @State private var minutesText: String = "01"
    @State private var secondsText: String = "00"
    
    private let lockManager = LockOverlayManager.shared
    
    private func syncTextsFromDuration() {
        let clamped = max(0, duration)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        hoursText = String(format: "%02d", min(99, h))
        minutesText = String(format: "%02d", m)
        secondsText = String(format: "%02d", s)
    }

    private func sanitizeAndUpdateDuration() {
        // Keep only digits and clamp
        let h = min(99, Int(hoursText.filter { $0.isNumber }) ?? 0)
        let m = min(59, Int(minutesText.filter { $0.isNumber }) ?? 0)
        let s = min(59, Int(secondsText.filter { $0.isNumber }) ?? 0)
        hoursText = String(format: "%02d", h)
        minutesText = String(format: "%02d", m)
        secondsText = String(format: "%02d", s)
        duration = h * 3600 + m * 60 + s
    }
    
    var body: some View {
        
        HStack {
            
            VStack(alignment: .leading, spacing: 12) {
                Text("Focus Mode")
                    .font(.title3)
                    .bold()
                
                
                HStack {
                    HStack(spacing: 4) {
                        TextField("HH", text: Binding(
                            get: { hoursText },
                            set: { new in
                                let digits = new.filter { $0.isNumber }
                                let truncated = String(digits.prefix(2))
                                hoursText = truncated
                                sanitizeAndUpdateDuration()
                            }
                        ))
                        .frame(width: 36)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        
                        Text(":")
                        
                        
                        TextField("MM", text: Binding(
                            get: { minutesText },
                            set: { new in
                                let digits = new.filter { $0.isNumber }
                                let truncated = String(digits.prefix(2))
                                minutesText = truncated
                                sanitizeAndUpdateDuration()
                            }
                        ))
                        .frame(width: 36)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        
                        Text(":")
                        
                        
                        TextField("SS", text: Binding(
                            get: { secondsText },
                            set: { new in
                                let digits = new.filter { $0.isNumber }
                                let truncated = String(digits.prefix(2))
                                secondsText = truncated
                                sanitizeAndUpdateDuration()
                            }
                        ))
                        .frame(width: 36)
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                    }
                    .font(.system(size: 17, weight: .regular, design: .monospaced))
                    .onAppear { syncTextsFromDuration() }
                    .onChange(of: duration) { _, _ in syncTextsFromDuration() }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Duration in hours, minutes and seconds")
                    
                    
                    
                }
                
                
                
                
                
            }
            
            
            Spacer()
            
            Button(action: activateByeBye) {
                HStack {
                    Image(systemName: "lock.fill")
                        .padding(10)
                        .font(Font.largeTitle.bold())
                    
                }
            }
            .buttonBorderShape(.circle)
            .buttonStyle(.borderedProminent)
        
        
    }
        
    }
    
    private func activateByeBye() {
        let clamped = max(0, duration)
        guard clamped > 0 else { return }
        lockManager.show(duration: clamped)
    }
}

