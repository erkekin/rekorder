import SwiftUI

/// Wraps child views in `GlassEffectContainer` on macOS 26+, falling back to a plain group on macOS 15.
struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Applies native macOS 26 Liquid Glass (`glassEffect`) with a graceful frosted fallback on macOS 15.
struct LiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let tint: Color?

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(resolvedGlass, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(
                    shape.fill((tint ?? .clear).opacity(tint == nil ? 0 : 0.16))
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                )
                .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 6)
        }
    }

    @available(macOS 26.0, *)
    private var resolvedGlass: Glass {
        let effectiveTint = tint ?? Color.black.opacity(0.14)
        var glass: Glass = .clear.tint(effectiveTint)
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }
}

extension View {
    func liquidGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        modifier(LiquidGlassModifier(shape: shape, interactive: interactive, tint: tint))
    }
}

enum ControlCenterButtonShape {
    case capsule
    case circle
}

/// Applies Apple's native macOS 26.1+ `.buttonStyle(.glass(.clear.tint(...)))` for authentic
/// Control Center Liquid Glass press wobble, shimmer, and lensing, with fallbacks for older macOS.
struct ControlCenterGlassButtonModifier: ViewModifier {
    let shape: ControlCenterButtonShape
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.1, *) {
            let base = Glass.clear.tint(tint ?? Color.black.opacity(0.14))
            let glass = interactive ? base.interactive() : base
            switch shape {
            case .capsule:
                content
                    .buttonStyle(.glass(glass))
                    .buttonBorderShape(.capsule)
            case .circle:
                content
                    .buttonStyle(.glass(glass))
                    .buttonBorderShape(.circle)
            }
        } else if #available(macOS 26.0, *) {
            switch shape {
            case .capsule:
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            case .circle:
                content
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            }
        } else {
            switch shape {
            case .capsule:
                content.buttonStyle(FallbackGlassButtonStyle(shape: Capsule(), tint: tint))
            case .circle:
                content.buttonStyle(FallbackGlassButtonStyle(shape: Circle(), tint: tint))
            }
        }
    }
}

private struct FallbackGlassButtonStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .liquidGlass(in: shape, interactive: true, tint: tint)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension View {
    func controlCenterGlassButton(
        shape: ControlCenterButtonShape = .capsule,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(ControlCenterGlassButtonModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

/// Elastic spring wobble for solid buttons inside glass tiles (e.g. Rec / Pause).
struct ControlCenterBounceButtonStyle: ButtonStyle {
    var pressScale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressScale : 1.0)
            .brightness(configuration.isPressed ? 0.08 : 0)
            .animation(
                .spring(response: 0.26, dampingFraction: 0.48, blendDuration: 0),
                value: configuration.isPressed
            )
    }
}

/// Control Center-style continuous capsule level bar (inspired by Display / Sound sliders).
struct GlassLevelBar: View {
    let systemImage: String
    let label: String
    let level: Float
    let isEnabled: Bool
    let accentColor: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.primary.opacity(0.9) : Color.secondary.opacity(0.45))
                .frame(width: 16, alignment: .center)

            GeometryReader { proxy in
                let clamped = CGFloat(min(max(level, 0), 1))
                let width = proxy.size.width
                let fillWidth = isEnabled ? max(clamped * width, clamped > 0.01 ? 8 : 0) : 0

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isEnabled ? 0.18 : 0.08))

                    if fillWidth > 0 {
                        Capsule(style: .continuous)
                            .fill(barFill(for: clamped))
                            .frame(width: fillWidth)
                    }
                }
            }
            .frame(height: 7)
            .animation(.linear(duration: 0.05), value: level)

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isEnabled ? .secondary : .tertiary)
                .frame(width: 38, alignment: .trailing)
        }
    }

    private func barFill(for level: CGFloat) -> Color {
        if level > 0.88 {
            return .red
        } else if level > 0.72 {
            return .orange
        } else {
            return accentColor
        }
    }
}
