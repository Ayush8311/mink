import CoreGraphics

public enum PanelGeometry {
    public static func frames(in visible: CGRect, preferredWidth: CGFloat, margin: CGFloat, right: Bool)
        -> (shown: CGRect, hidden: CGRect) {
        let width = min(preferredWidth, max(1, visible.width - 2 * margin))
        let height = max(1, visible.height - 2 * margin)
        let shownX = right ? visible.maxX - margin - width : visible.minX + margin
        let hiddenX = right ? visible.maxX + 4 : visible.minX - width - 4
        let y = visible.minY + margin
        return (CGRect(x: shownX, y: y, width: width, height: height),
                CGRect(x: hiddenX, y: y, width: width, height: height))
    }
}
