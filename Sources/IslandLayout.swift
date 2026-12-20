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
        hasNotch = notch > 0
        // Without a notch (older MacBooks, external displays) the island still hangs from the
        // top edge of the screen, over the middle of the menu bar, like a notch would.
        let menuBar = max(0, screen.maxY - visible.maxY)
        band = max(29, hasNotch ? notch : menuBar)
        top = screen.maxY
        center = screen.midX
        expandedWidth = min(screen.width, max(width, housingWidth + 112))

        let compactWidth = min(screen.width, max(180, housingWidth + 112))
        compact = CGRect(x: center - compactWidth / 2, y: top - band - 4,
                         width: compactWidth, height: band + 4)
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
