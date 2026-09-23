import SwiftUI

// Glass depth for the stats surfaces (the Overview hero and metric tiles): a real Liquid Glass card, faintly tinted with
// the accent, that tilts a few degrees toward the pointer with a specular highlight gliding across it. It's the one
// place content gets glass; tables, forms and the inspector stay opaque. Reduce Motion keeps the glass, drops the tilt.

private struct GlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .glassEffect(.regular.tint(tint), in: .rect(cornerRadius: cornerRadius))
    }
}

private struct TiltModifier: ViewModifier {
    let maxAngle: Double
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The pointer's position over the view, -1...1 on each axis; nil when it isn't over it.
    @State private var pointer: CGPoint?
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        let offset = reduceMotion ? nil : pointer
        content
            .overlay {
                // A soft specular highlight that follows the pointer, like light on a curved glass surface.
                if let offset {
                    RadialGradient(
                        colors: [.white.opacity(0.16), .clear],
                        center: UnitPoint(x: (offset.x + 1) / 2, y: (offset.y + 1) / 2),
                        startRadius: 0,
                        endRadius: max(size.width, size.height) * 0.7
                    )
                    .blendMode(.plusLighter)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .rotation3DEffect(
                .degrees((offset?.x ?? 0) * maxAngle),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.8
            )
            .rotation3DEffect(
                .degrees(-(offset?.y ?? 0) * maxAngle),
                axis: (x: 1, y: 0, z: 0),
                perspective: 0.8
            )
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard !reduceMotion, size.width > 0, size.height > 0 else { return }
                withAnimation(.smooth(duration: 0.35)) {
                    switch phase {
                    case .active(let location):
                        pointer = CGPoint(
                            x: min(max(location.x / size.width * 2 - 1, -1), 1),
                            y: min(max(location.y / size.height * 2 - 1, -1), 1)
                        )
                    case .ended:
                        pointer = nil
                    }
                }
            }
    }
}

extension View {
    /// A Liquid Glass card for stats, faintly tinted with the accent.
    func bsGlassPanel(
        cornerRadius: CGFloat = BSRadius.hero,
        tint: Color = BSColor.accent.opacity(0.06),
        padding: CGFloat = BSSpacing.xl
    ) -> some View {
        modifier(GlassPanelModifier(cornerRadius: cornerRadius, tint: tint, padding: padding))
    }

    /// A few degrees of 3D tilt toward the pointer, with a gliding highlight. Off under Reduce Motion.
    func bsTilt(maxAngle: Double = 3, cornerRadius: CGFloat = BSRadius.hero) -> some View {
        modifier(TiltModifier(maxAngle: maxAngle, cornerRadius: cornerRadius))
    }
}
