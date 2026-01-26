// MARK:
// MARK:  UpdateButton.swift
// MARK:  Blurrius
// MARK:
// MARK:  Created by Giuseppe, Alfio, Tiziano Maugeri on 27.12.2025.
// MARK:

import SwiftUI
import MRPKGUpdater


struct UpdateButton: View {
    @Binding var isChecking: Bool
    
    var body: some View {
        Button {
            isChecking = true
            checkForUpdates()
        } label: {
            VStack(spacing: 3) {
                
                Text(isChecking ? "Checking..." : "Check for Updates")
                    .animation(.default, value: isChecking)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [10, 5]), )
                            .fill(.secondary)
                    }
            }
        }
        .disabled(isChecking)
        
        
        
        
    }
    
    private func checkForUpdates() {
        
            
            
            let githubUser = "MexelRobi"   // MARK: GitHub username
            let githubRepo = "Blurrius"   // MARK: GitHub repository
            
            MRPKGUpdater.shared.checkGitHubPkgRelease(user: githubUser, repo: githubRepo) { available, version, downloadURL in
                if available, let version = version, let downloadURL = downloadURL {
                    print("New version available: \(version)")
                    // MARK: Show dialog, download, and install
                    MRPKGUpdater.shared.downloadAndInstallUpdate(downloadURL: downloadURL)
                    
                } else {
                    isChecking = false
                    DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = NSLocalizedString("No updates available", comment: "Alert title when no update is found")
                    alert.informativeText = NSLocalizedString("You are already using the latest version.", comment: "Alert description when no update is found")
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: NSLocalizedString("OK", comment: "OK button title"))
                    alert.runModal()
                }
            }
        }
    }
    
}
