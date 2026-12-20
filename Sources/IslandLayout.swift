import Foundation

struct IslandLayout {
    let band: CGFloat
    let hasNotch: Bool
    let compact: CGRect
    let trigger: CGRect
    private let top: CGFloat
    private let center: CGFloat
    private let expandedWidth: CGFloat

    init(screen: CGRect, visible: CGRect, notch: CGFloat, housingWidth: CGFloat, width: CGFloat = 440) {
        band = max(29, notch)
        hasNotch = notch > 0
        top = hasNotch ? screen.maxY : visible.maxY
        center = screen.midX
        expandedWidth = min(screen.width, max(width, housingWidth + 112))

        // Closed, the island hugs the camera notch: same height, just enough room on each side.
        let compactWidth = min(screen.width, max(180, housingWidth + 64))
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
