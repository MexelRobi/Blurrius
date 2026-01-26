import SwiftUI

// MARK: MARK: - View+CardStyle
// MARK: A reusable card-style modifier for SwiftUI views with optional glass effect on macOS 26+
public extension View {
    // MARK: MARK: API
    @ViewBuilder
    func cardStyle(cornerRadius: CGFloat, padding: CGFloat = 20, glass: Bool = true) -> some View {
        if #available(macOS 26.0, *) {
            self
                .padding(padding)
                .frame(minHeight: 60)
                .frame(maxWidth: 300, alignment: .leading)
                .glassEffect(glass ? .clear : .regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.clear)
                }
                .buttonStyle(.plain)
                .toggleStyle(.switch)
        } else {
            self
                .padding(padding)
                .frame(minHeight: 60)
                .frame(maxWidth: 300, alignment: .leading)
                .cornerRadius(cornerRadius)
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                        
                        .stroke(Color.white.opacity(1.0), lineWidth: 0.5)
                )
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .buttonStyle(.plain)
                .toggleStyle(.switch)
        }
    }
}
