import SwiftUI

/// Faint “!” placed after a label. Hover shows a normal-width annotation bubble.
struct HintMark: View {
    let text: String
    private let bubbleWidth: CGFloat = 248

    @State private var hovering = false

    var body: some View {
        Image(systemName: "exclamationmark.circle")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 2)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .accessibilityLabel(text)
            // Zero-size background escapes the icon’s narrow layout proposal so the
            // bubble keeps a readable width instead of collapsing into a tall strip.
            .background(alignment: .topLeading) {
                Group {
                    if hovering {
                        Text(text)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(width: bubbleWidth, alignment: .leading)
                            .background {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(.ultraThinMaterial)
                                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                            }
                            .offset(x: -6, y: 20)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: 0, height: 0, alignment: .topLeading)
            }
            .zIndex(hovering ? 200 : 0)
            .animation(.easeOut(duration: 0.08), value: hovering)
    }
}
