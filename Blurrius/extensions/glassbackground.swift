//
//  glassbackground.swift
//  Blurrius
//
//  Created by Giuseppe, Alfio, Tiziano Maugeri on 27.01.2026.
//


import SwiftUI



public extension View {
    
    @ViewBuilder
    func glassbackground(glass: Bool = true, blur: CGFloat = 5.0) -> some View {
        if #available(macOS 26.0, *) {
            self
                
                .background(
                    Rectangle()
                        .fill(.clear)
                        .glassEffect(glass ? .clear : .regular, in: Rectangle())
                        .blur(radius: blur)
                )
                
                
                
        } else {
            self
                
                
                
                
                .background(
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .blur(radius: blur)
                )
                
                
                
        }
    }
}
