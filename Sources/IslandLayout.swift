import SwiftUI

/// The camera housing's outline: square to the top edge, with small inward curves where it meets
/// the screen edge, rounded at the bottom. The closed island uses it so it reads as the notch itself.
struct NotchShape: Shape {
    var ear: CGFloat = 6
    var radius: CGFloat = 11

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
    let band: CGFloat
    let hasNotch: Bool
    let compact: CGRect
    let trigger: CGRect
    private let top: CGFloat
    private let center: CGFloat
    private let notchLeft: CGFloat
    private let expandedWidth: CGFloat

    init(screen: CGRect, visible: CGRect, notch: CGFloat, housingWidth: CGFloat, width: CGFloat = 440) {
        band = max(29, notch)
        hasNotch = notch > 0
        top = hasNotch ? screen.maxY : visible.maxY
        center = screen.midX
        notchLeft = center - housingWidth / 2
        expandedWidth = min(screen.width, max(width, housingWidth + 112))

        // Closed on a notched Mac, the island is exactly as tall as the camera housing and only
        // a little wider, so it reads as the notch growing rather than a bar below it.
        let compactWidth = min(screen.width, max(180, housingWidth + (hasNotch ? 76 : 112)))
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

    /// The closed island, slid to the right of the notch when the front app's menus reach it,
    /// so it never covers them. `menusEnd` is where those menus stop (nil: no menus).
    func compact(extra: CGFloat, menusEnd: CGFloat?) -> (frame: CGRect, shifted: Bool) {
        let frame = compact(extra: extra)
        guard hasNotch, let menusEnd, frame.minX < menusEnd + 6 else { return (frame, false) }
        let left = min(12, max(0, notchLeft - menusEnd - 6))
        return (frame.offsetBy(dx: notchLeft - left - frame.minX, dy: 0), true)
    }

    func expanded(depth: CGFloat) -> CGRect {
        let height = band + depth
        return CGRect(x: center - expandedWidth / 2, y: top - height,
                      width: expandedWidth, height: height)
    }
}
