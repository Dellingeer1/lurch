import CoreGraphics

public struct MenuBarZones: Sendable, Equatable {
    public let hiddenSpan: ClosedRange<CGFloat>?
    public let visibleSpan: ClosedRange<CGFloat>
    public let hiddenCount: Int
    public let visibleCount: Int
    public let behindNotchCount: Int

    public init(
        hiddenSpan: ClosedRange<CGFloat>?,
        visibleSpan: ClosedRange<CGFloat>,
        hiddenCount: Int,
        visibleCount: Int,
        behindNotchCount: Int
    ) {
        self.hiddenSpan = hiddenSpan
        self.visibleSpan = visibleSpan
        self.hiddenCount = hiddenCount
        self.visibleCount = visibleCount
        self.behindNotchCount = behindNotchCount
    }

    public static func classify(
        itemFrames: [CGRect],
        separator: CGRect,
        notch: ClosedRange<CGFloat>?
    ) -> MenuBarZones {
        var minHiddenX: CGFloat?
        var maxVisibleX = separator.maxX
        var hiddenCount = 0
        var visibleCount = 0
        var behindNotchCount = 0

        for item in itemFrames {
            if item.midX < separator.midX {
                hiddenCount += 1
                minHiddenX = minHiddenX.map { min($0, item.minX) } ?? item.minX
            } else {
                visibleCount += 1
                maxVisibleX = max(maxVisibleX, item.maxX)
            }

            if let notch, item.midX <= notch.upperBound {
                behindNotchCount += 1
            }
        }

        let hiddenSpan = minHiddenX.map { min($0, separator.minX)...separator.minX }
        let visibleSpan = separator.maxX...maxVisibleX

        return MenuBarZones(
            hiddenSpan: hiddenSpan,
            visibleSpan: visibleSpan,
            hiddenCount: hiddenCount,
            visibleCount: visibleCount,
            behindNotchCount: behindNotchCount
        )
    }
}
