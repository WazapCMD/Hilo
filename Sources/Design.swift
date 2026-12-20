import AppKit
import SwiftUI

// MARK: - Tokens

enum Hilo {
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.78)
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.82)
    static let soft = Animation.easeInOut(duration: 0.35)

    static let charge = Color(red: 0.29, green: 0.86, blue: 0.47)
    static let warning = Color(red: 1.0, green: 0.62, blue: 0.20)
    static let danger = Color(red: 1.0, green: 0.33, blue: 0.33)

    /// A lighter, more luminous version of an artwork tint, so accents stay readable on clear glass.
    static func accent(_ tint: NSColor?) -> Color {
        guard let tint = tint?.usingColorSpace(.sRGB) else { return .white }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        tint.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(hue: hue, saturation: min(0.75, saturation * 1.1), brightness: max(0.86, brightness))
    }

    static func time(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds.isFinite ? seconds : 0))
        return whole >= 3600
            ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
            : String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - Buttons

/// Springy press feedback shared by every control in Hilo.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(Hilo.snappy, value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Glass pill used for secondary actions (Open Spotify, Retry…).
struct GlassPillStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(prominent ? .black : .white)
            .background {
                Capsule().fill(prominent ? AnyShapeStyle(.white.opacity(0.92))
                                         : AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.07)],
                                                                        startPoint: .top, endPoint: .bottom)))
            }
            .overlay { Capsule().strokeBorder(.white.opacity(prominent ? 0 : 0.16), lineWidth: 0.75) }
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Hilo.snappy, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct GlassIconButton: View {
    let icon: String
    let label: String
    var size: CGFloat = 28
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.39, weight: .semibold))
                .frame(width: size, height: size)
                .background(.white.opacity(hovering ? 0.17 : 0.09), in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(hovering ? 0.22 : 0.11), lineWidth: 0.75) }
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(hovering ? .white : silver)
        .onHover { inside in withAnimation(Hilo.snappy) { hovering = inside } }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Audio visualizer

/// Live-activity equalizer. Bars dance while playing and settle when paused.
struct AudioBars: View {
    let playing: Bool
    var color: Color = .white
    var count = 4
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: max(1.5, height * 0.14)) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: max(2, height * 0.2), height: height * level(index, t))
                }
            }
            .frame(height: height)
            .animation(.easeOut(duration: 0.25), value: playing)
        }
        .accessibilityHidden(true)
    }

    private func level(_ index: Int, _ t: Double) -> CGFloat {
        guard playing, !reduceMotion else { return 0.22 }
        let i = Double(index)
        let wave = sin(t * (5.1 + i * 1.7) + i * 1.3) * 0.5 + sin(t * (8.3 - i * 0.9) + i * 2.1) * 0.3
        return CGFloat(0.42 + wave * 0.5).clamped(0.18, 1)
    }
}

extension Comparable {
    func clamped(_ low: Self, _ high: Self) -> Self { min(high, max(low, self)) }
}

// MARK: - Marquee

/// Scrolls text horizontally when it doesn't fit, with soft faded edges.
struct Marquee: View {
    let text: String
    let font: Font
    var speed: Double = 28
    @State private var textWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { area in
            let overflow = textWidth - area.size.width
            let gap: CGFloat = 36
            Group {
                if overflow > 1, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                        let cycle = Double(textWidth + gap) / speed
                        let pause = 2.2
                        let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle + pause)
                        let offset = phase < pause ? 0 : CGFloat((phase - pause) * speed)
                        HStack(spacing: gap) {
                            label
                            label
                        }
                        .offset(x: -offset)
                    }
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.05),
                            .init(color: .black, location: 0.93),
                            .init(color: .clear, location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                    }
                } else {
                    label.truncationMode(.tail)
                }
            }
            .frame(width: area.size.width, alignment: .leading)
            .clipped()
        }
        .frame(height: lineHeight)
        .background {
            label.fixedSize().hidden()
                .background(GeometryReader { proxy in
                    Color.clear.onAppear { textWidth = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, width in textWidth = width }
                })
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    private var label: some View { Text(text).font(font).lineLimit(1).fixedSize() }
    private var lineHeight: CGFloat { NSFont.systemFont(ofSize: 17).boundingRectForFont.height * 0.95 }
}

// MARK: - 3D tilt

/// Tilts a card in 3D toward the pointer and sweeps a specular glare across it.
struct Tilt3D: ViewModifier {
    var maxAngle: Double = 14
    var cornerRadius: CGFloat = 16
    var glare = true
    @State private var point: CGPoint?
    @State private var size: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let nx = point.map { ($0.x / max(1, size.width)) * 2 - 1 } ?? 0
        let ny = point.map { ($0.y / max(1, size.height)) * 2 - 1 } ?? 0
        let active = point != nil && !reduceMotion
        content
            .overlay {
                if glare {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(RadialGradient(colors: [.white.opacity(active ? 0.32 : 0), .clear],
                                             center: UnitPoint(x: (nx + 1) / 2, y: (ny + 1) / 2),
                                             startRadius: 2, endRadius: max(size.width, size.height) * 0.9))
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                }
            }
            .background(GeometryReader { proxy in
                Color.clear.onAppear { size = proxy.size }
                    .onChange(of: proxy.size) { _, new in size = new }
            })
            .rotation3DEffect(.degrees(active ? -ny * maxAngle : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .rotation3DEffect(.degrees(active ? nx * maxAngle : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            .scaleEffect(active ? 1.04 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: point)
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): point = location
                case .ended: point = nil
                }
            }
    }
}

extension View {
    func tilt3D(maxAngle: Double = 14, cornerRadius: CGFloat = 16, glare: Bool = true) -> some View {
        modifier(Tilt3D(maxAngle: maxAngle, cornerRadius: cornerRadius, glare: glare))
    }

    /// Mirror reflection below the view, fading into the floor, like Cover Flow.
    func reflection(opacity: Double = 0.22, fraction: CGFloat = 0.32, spacing: CGFloat = 6) -> some View {
        modifier(Reflection(opacity: opacity, fraction: fraction, spacing: spacing))
    }

    /// Soft drop shadow that keeps text legible on clear glass.
    func legible(_ strength: Double = 0.45) -> some View {
        shadow(color: .black.opacity(strength), radius: 1.6, x: 0, y: 0.6)
    }
}

private struct Reflection: ViewModifier {
    let opacity: Double
    let fraction: CGFloat
    let spacing: CGFloat

    func body(content: Content) -> some View {
        content.background(alignment: .bottom) {
            GeometryReader { proxy in
                content
                    .scaleEffect(x: 1, y: -1, anchor: .center)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(opacity), location: 0),
                            .init(color: .clear, location: fraction)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .blur(radius: 1.2)
                    .offset(y: proxy.size.height + spacing)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Glass spotlight

/// A soft light that follows the pointer across a glass surface.
struct Spotlight: View {
    let point: CGPoint?
    var radius: CGFloat = 170
    var strength: Double = 0.09

    var body: some View {
        GeometryReader { proxy in
            if let point {
                RadialGradient(colors: [.white.opacity(strength), .clear],
                               center: UnitPoint(x: point.x / max(1, proxy.size.width),
                                                 y: point.y / max(1, proxy.size.height)),
                               startRadius: 0, endRadius: radius)
                    .blendMode(.plusLighter)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Ambient backdrop

/// Slowly drifting, heavily blurred artwork — the "living" background of the full-screen scene.
struct AmbientBackdrop: View {
    let image: NSImage?
    let tint: NSColor?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { area in
            let side = max(area.size.width, area.size.height) * 1.5
            ZStack {
                Color(red: 0.04, green: 0.04, blue: 0.05)
                if let image {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion)) { context in
                        let t = context.date.timeIntervalSinceReferenceDate
                        ZStack {
                            blob(image, side: side)
                                .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 360) * 4))
                                .offset(x: CGFloat(sin(t / 9)) * area.size.width * 0.12,
                                        y: CGFloat(cos(t / 11)) * area.size.height * 0.10)
                            blob(image, side: side * 0.75)
                                .rotationEffect(.degrees(-t.truncatingRemainder(dividingBy: 360) * 6 + 90))
                                .offset(x: CGFloat(cos(t / 7)) * area.size.width * 0.18,
                                        y: CGFloat(sin(t / 13)) * area.size.height * 0.15)
                                .blendMode(.screen)
                                .opacity(0.55)
                        }
                        .frame(width: area.size.width, height: area.size.height)
                    }
                    .blur(radius: 90)
                    .saturation(1.35)
                    .opacity(0.85)
                    .transition(.opacity)
                    .id(ObjectIdentifier(image))
                } else if let tint {
                    RadialGradient(colors: [Color(nsColor: tint).opacity(0.5), .clear],
                                   center: .center, startRadius: 0, endRadius: side / 2)
                }
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.05), .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: area.size.width, height: area.size.height)
            .clipped()
            .animation(.easeInOut(duration: 0.9), value: image.map(ObjectIdentifier.init))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func blob(_ image: NSImage, side: CGFloat) -> some View {
        Image(nsImage: image).resizable().interpolation(.low).scaledToFill()
            .frame(width: side, height: side)
            .clipShape(Circle())
    }
}
