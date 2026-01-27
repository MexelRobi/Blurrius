//
//  ByeByeWidget.swift
//  Blurrius
//
//  Created by Giuseppe, Alfio, Tiziano Maugeri on 26.01.2026.
//


import SwiftUI

struct ByeByeWidget: View {
    
    // Timer in Minuten & Sekunden
    @State private var selectedMinutes: Int = 1
    @State private var selectedSeconds: Int = 0
    
    private let lockManager = LockOverlayManager()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bye Bye Mode")
                .font(.headline)
            
            HStack {
                // Minuten Picker
                Picker("Minuten", selection: $selectedMinutes) {
                    ForEach(0..<61) { Text("\($0) min") }
                }
                .frame(width: 100)
                .clipped()
                .labelsHidden()
                .pickerStyle(.menu)
                
                // Sekunden Picker
                Picker("Sekunden", selection: $selectedSeconds) {
                    ForEach(0..<60) { Text("\($0) s") }
                }
                .frame(width: 80)
                .clipped()
                .labelsHidden()
                .pickerStyle(.menu)
                
                Button(action: activateByeBye) {
                    HStack {
                        Image(systemName: "lock.fill")
                        Text("Start")
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        
    }
    
    private func activateByeBye() {
        let duration = selectedMinutes * 60 + selectedSeconds
        guard duration > 0 else { return }
        lockManager.show(duration: duration)
    }
}
