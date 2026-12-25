import SwiftUI

enum IslandLayout {
    // Beside a physical notch the island is exactly as wide as the notch until it has something to show,
    // because it covers the menu bar icons it reaches.
    static func compactSize(notchWidth: CGFloat, baseHeight: CGFloat, content: CompactContent) -> CGSize {
        let wings = content.wing * 2
        let width = notchWidth > 0
            ? notchWidth + (wings > 0 ? wings + IslandChrome.compactShoulder * 2 : 0)
            : max(128, wings + 24 + IslandChrome.compactShoulder * 2)
        return CGSize(width: max(width, content.row.width), height: baseHeight + content.row.height)
    }

    static let visibleUsageCreditRows = 3
    static let usageCreditRowHeight: CGFloat = 19

    static func usageCreditDetailHeight(rows: Int) -> CGFloat {
        CGFloat(min(rows, visibleUsageCreditRows)) * usageCreditRowHeight
    }

    static func size(baseWidth: CGFloat, baseHeight: CGFloat, hasNotch: Bool, tab: IslandTab, expandedLyrics: Bool,
                     usageCreditRows: Int = 0, musicError: Bool = false) -> CGSize {
        let dockWidth = hasNotch ? baseWidth + 330 : 430
        switch tab {
        case .music:
            return CGSize(width: max(dockWidth, baseWidth + 250),
                          height: baseHeight + (hasNotch ? 179 : 169) + (expandedLyrics ? 62 : 0) + (musicError ? 27 : 0))
        case .overview:
            return CGSize(width: dockWidth, height: baseHeight + 266)
        case .notes:
            return CGSize(width: dockWidth + 20, height: baseHeight + 323)
        case .clipboard:
            return CGSize(width: dockWidth + 42, height: baseHeight + 381)
        case .display:
            return CGSize(width: dockWidth + 30, height: baseHeight + 378)
        case .usage:
            let creditHeight = usageCreditRows > 0 ? usageCreditDetailHeight(rows: usageCreditRows) + 47 : 0
            return CGSize(width: dockWidth + 12, height: baseHeight + 298 + creditHeight)
        case .timer:
            return CGSize(width: dockWidth, height: baseHeight + 226)
        case .shelf:
            return CGSize(width: dockWidth + 12, height: baseHeight + 300)
        case .settings:
            return CGSize(width: dockWidth + 16, height: baseHeight + 384)
        }
    }
}

enum NotchPointer {
    static func isAtTop(_ pointer: CGPoint, screen: CGRect, islandWidth: CGFloat) -> Bool {
        // Never reach past the island, or moving to a neighboring menu bar icon would open it.
        let halfWidth = islandWidth / 2
        return abs(pointer.x - screen.midX) <= halfWidth &&
            pointer.y <= screen.maxY + 1 && pointer.y >= screen.maxY - 4
    }
}

struct IslandPointerDismissal {
    private var visited = false
    private var leftAt: TimeInterval?

    mutating func update(inside: Bool, interacting: Bool, now: TimeInterval) -> Bool {
        if inside { visited = true }
        guard visited, !inside, !interacting else {
            leftAt = nil
            return false
        }
        if let leftAt { return now - leftAt >= 0.12 }
        leftAt = now
        return false
    }
}

enum IslandChrome {
    static let compactShoulder: CGFloat = 6
    static let compactBottomRadius: CGFloat = 12
    static let expandedShoulder: CGFloat = 34
    static let expandedBottomRadius: CGFloat = 44
    static let floatingRadius: CGFloat = 29
    static let noteBottomInset: CGFloat = 24
    static func noteRadius(hasNotch: Bool) -> CGFloat {
        max(12, (hasNotch ? expandedBottomRadius : floatingRadius) - noteBottomInset)
    }

    static func contentInset(hasNotch: Bool) -> CGFloat {
        hasNotch ? expandedShoulder + 26 : 32
    }
}

enum IslandMotion {
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.76)
    static let close = Animation.spring(response: 0.36, dampingFraction: 0.90)
    static let page = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let activity = Animation.spring(response: 0.46, dampingFraction: 0.72)
    // Transparent room around the island for the spring overshoot and the shadow.
    static let margin: CGFloat = 44
}

enum IslandDockMotion {
    static let buttonWidth: CGFloat = 28
    static let spacing: CGFloat = 4

    static func influence(pointer: CGFloat?, index: Int) -> CGFloat {
        guard let pointer else { return 0 }
        let pitch = buttonWidth + spacing
        let center = buttonWidth / 2 + pitch * CGFloat(index)
        let distance = (pointer - center) / (pitch * 1.8)
        return exp(-distance * distance * 2.6)
    }
}
