import AppKit
import CoreGraphics
import MenuBarCore

@MainActor
enum StatusBarWindows {
    private static let maxItemWidth: CGFloat = 1000
    private static let stripHeightTolerance: CGFloat = 2
    private static let separatorMatchTolerance: CGFloat = 1

    static func itemFrames(
        inMenuBarStrip menuBarStrip: CGRect,
        excludingWindowNumber: Int?,
        excludingSeparatorFrame: CGRect? = nil
    ) -> [CGRect] {
        guard let primaryHeight = primaryScreenHeight(),
              let rawList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]] else {
            return []
        }

        let statusWindowLevel = Int(CGWindowLevelForKey(.statusWindow))
        let layerKey = kCGWindowLayer as String
        let numberKey = kCGWindowNumber as String
        let boundsKey = kCGWindowBounds as String
        let maxHeight = menuBarStrip.height + stripHeightTolerance

        var frames: [CGRect] = []
        for entry in rawList {
            guard let layer = (entry[layerKey] as? NSNumber)?.intValue,
                  layer == statusWindowLevel else {
                continue
            }
            if let excludingWindowNumber,
               let windowNumber = (entry[numberKey] as? NSNumber)?.intValue,
               windowNumber == excludingWindowNumber {
                continue
            }
            guard let boundsDict = entry[boundsKey] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 0,
                  bounds.width < maxItemWidth,
                  bounds.height > 0,
                  bounds.height <= maxHeight else {
                continue
            }

            let appKitFrame = MenuBarGeometry.appKitRect(
                fromWindowServerBounds: bounds,
                primaryScreenHeight: primaryHeight
            )
            if let excludingSeparatorFrame,
               framesMatch(appKitFrame, excludingSeparatorFrame) {
                continue
            }
            if appKitFrame.intersects(menuBarStrip) {
                frames.append(appKitFrame)
            }
        }
        return frames
    }

    static func hasOpenPopupMenu() -> Bool {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        let popupMenuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let layerKey = kCGWindowLayer as String
        let alphaKey = kCGWindowAlpha as String

        for entry in rawList {
            guard let layer = (entry[layerKey] as? NSNumber)?.intValue,
                  layer == popupMenuLevel else {
                continue
            }
            let alpha = (entry[alphaKey] as? NSNumber)?.doubleValue ?? 1
            if alpha > 0 {
                return true
            }
        }
        return false
    }

    private static func framesMatch(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) <= separatorMatchTolerance &&
            abs(first.maxX - second.maxX) <= separatorMatchTolerance &&
            abs(first.minY - second.minY) <= separatorMatchTolerance &&
            abs(first.maxY - second.maxY) <= separatorMatchTolerance
    }

    private static func primaryScreenHeight() -> CGFloat? {
        NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height
    }
}
