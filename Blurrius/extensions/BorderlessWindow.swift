// MARK:
// MARK:  BorderlessWindow.swift
// MARK:  Blurrius
// MARK:
// MARK:  Created by Giuseppe, Alfio, Tiziano Maugeri on 30.12.2025.
// MARK:


import AppKit


class BorderlessWindow: NSWindow {
    override var canBecomeKey: Bool {
        return true
    }

    override var canBecomeMain: Bool {
        return true
    }
    
  
}
