import SwiftUI

/// The camera housing's outline: square to the screen edge with small inward curves where it
/// meets the top ("ears"), rounded at the bottom. Hilo's island uses it so it reads as the notch growing.
struct NotchShape: Shape {
    var ear: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, radius) }
        set { ear = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let e = min(ear, rect.width / 4)
        let r = max(0, min(radius, (rect.width - 2 * e) / 2, rect.height - e))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + e, y: rect.minY + e), control: CGPoint(x: rect.minX + e, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + e, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + e + r, y: rect.maxY), control: CGPoint(x: rect.minX + e, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - e - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - e, y: rect.maxY - r), control: CGPoint(x: rect.maxX - e, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - e, y: rect.minY + e))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - e, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

struct IslandLayout {
    /// Width of each inward curve where the island meets the top of the screen.
    static let ear: CGFloat = 8

    let band: CGFloat
    let hasNotch: Bool
    let compact: CGRect
    let trigger: CGRect
    private let top: CGFloat
    private let center: CGFloat
    private let expandedWidth: CGFloat

    init(screen: CGRect, visible: CGRect, notch: CGFloat, housingWidth: CGFloat, width: CGFloat = 440) {
        hasNotch = notch > 0
        // Without a notch (older MacBooks, external displays) the island still hangs from the
        // top edge of the screen, over the middle of the menu bar, like a notch would.
        let menuBar = max(0, screen.maxY - visible.maxY)
        band = max(29, hasNotch ? notch : menuBar)
        top = screen.maxY
        center = screen.midX
        expandedWidth = min(screen.width, max(width, housingWidth + 112) + 2 * Self.ear)

        // Closed, the island is exactly as tall as the camera notch so it reads as the notch itself.
        let compactWidth = min(screen.width, max(180, housingWidth + 112) + 2 * Self.ear)
        let compactHeight = hasNotch ? band : band + 4
        compact = CGRect(x: center - compactWidth / 2, y: top - compactHeight,
                         width: compactWidth, height: compactHeight)
        let triggerWidth = min(screen.width, max(95, housingWidth + 16))
        trigger = CGRect(x: center - triggerWidth / 2, y: top - band - 8,
                         width: triggerWidth, height: band + 9)
    }

    /// The compact island, widened symmetrically when a live activity needs room beside the notch.
    func compact(extra: CGFloat) -> CGRect {
        guard extra > 0 else { return compact }
        return compact.insetBy(dx: -extra / 2, dy: 0)
    }

    func expanded(depth: CGFloat) -> CGRect {
        let height = band + depth
        return CGRect(x: center - expandedWidth / 2, y: top - height,
                      width: expandedWidth, height: height)
    }
}
