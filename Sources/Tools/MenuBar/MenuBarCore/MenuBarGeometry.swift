import CoreGraphics

public enum MenuBarGeometry: Sendable {
    public static func menuBarStrip(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        statusBarThickness: CGFloat
    ) -> CGRect {
        let height = max(0, screenFrame.maxY - visibleFrame.maxY, safeAreaTop, statusBarThickness)
        return CGRect(
            x: screenFrame.minX,
            y: screenFrame.maxY - height,
            width: screenFrame.width,
            height: height
        )
    }

    public static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        guard !rect.isNull, !rect.isEmpty else {
            return false
        }
        return point.x >= rect.minX &&
            point.x <= rect.maxX &&
            point.y >= rect.minY &&
            point.y <= rect.maxY
    }

    public static func appKitRect(
        fromWindowServerBounds bounds: CGRect,
        primaryScreenHeight: CGFloat
    ) -> CGRect {
        CGRect(
            x: bounds.minX,
            y: primaryScreenHeight - bounds.minY - bounds.height,
            width: bounds.width,
            height: bounds.height
        )
    }

    public static func notchRange(
        screenFrame: CGRect,
        topLeftArea: CGRect?,
        topRightArea: CGRect?
    ) -> ClosedRange<CGFloat>? {
        guard var left = topLeftArea, var right = topRightArea else {
            return nil
        }
        guard !left.isNull, !right.isNull else {
            return nil
        }
        let leftInside =
            left.minX >= screenFrame.minX &&
            left.maxX <= screenFrame.maxX &&
            left.minY >= screenFrame.minY &&
            left.maxY <= screenFrame.maxY
        let rightInside =
            right.minX >= screenFrame.minX &&
            right.maxX <= screenFrame.maxX &&
            right.minY >= screenFrame.minY &&
            right.maxY <= screenFrame.maxY
        if !leftInside || !rightInside {
            left = left.offsetBy(dx: screenFrame.origin.x, dy: screenFrame.origin.y)
            right = right.offsetBy(dx: screenFrame.origin.x, dy: screenFrame.origin.y)
        }
        guard right.minX > left.maxX else {
            return nil
        }
        return left.maxX...right.minX
    }

    public static func canCollapse(separator: CGRect?, toggle: CGRect?) -> Bool {
        guard let separator, let toggle else {
            return false
        }
        return separator.maxX <= toggle.minX + 1
    }
}
