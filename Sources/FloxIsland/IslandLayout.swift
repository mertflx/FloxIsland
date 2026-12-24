import Foundation

enum IslandLayout {
    static let noticeSize = CGSize(width: 320, height: 36)
    static let timerRowHeight: CGFloat = 26
    static let lyricsRowSize = CGSize(width: 345, height: 47)

    // Rows shown under the closed island. A notice briefly replaces the others.
    static func dropSize(notice: Bool, timer: Bool, lyrics: Bool) -> CGSize {
        if notice { return noticeSize }
        return CGSize(width: lyrics ? lyricsRowSize.width : 0,
                      height: (timer ? timerRowHeight : 0) + (lyrics ? lyricsRowSize.height : 0))
    }

    // The menu bar draws its icons in the same layer as the island. Beside a physical notch,
    // stay exactly as wide as the notch unless the user asked for the cover and equalizer.
    static func compactSize(notchWidth: CGFloat, baseHeight: CGFloat, menuBarHeight: CGFloat,
                            mediaAvailable: Bool, wings: Bool, drop: CGSize) -> CGSize {
        let width: CGFloat
        if notchWidth > 0 { width = wings && mediaAvailable ? notchWidth + 86 : notchWidth }
        else { width = mediaAvailable ? 193 : 128 }
        let top = notchWidth > 0 && drop.height > 0 ? max(baseHeight, menuBarHeight) : baseHeight
        return CGSize(width: max(width, drop.width), height: top + drop.height)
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
            let creditHeight = usageCreditRows > 0 ? usageCreditDetailHeight(rows: usageCreditRows) + 4 : 0
            return CGSize(width: dockWidth + 12, height: baseHeight + 282 + creditHeight)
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
    static func isAtTop(_ pointer: CGPoint, screen: CGRect, notchWidth: CGFloat) -> Bool {
        // Never reach past the notch, or moving to a neighboring menu bar icon would open the island over it.
        let halfWidth = notchWidth > 0 ? notchWidth / 2 : 70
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
    static let expansionSeconds: TimeInterval = 0.50
    static let contractionSeconds: TimeInterval = 0.23
    static let pageSeconds: TimeInterval = 0.56

    static func eased(_ timeFraction: Double) -> CGFloat {
        let t = CGFloat(min(1, max(0, timeFraction)))
        return t * t * (3 - 2 * t)
    }

    static func interpolate(_ start: CGFloat, _ end: CGFloat, at progress: CGFloat) -> CGFloat {
        start + (end - start) * progress
    }

    static func frame(from start: CGRect, to end: CGRect, at progress: CGFloat) -> CGRect {
        CGRect(x: interpolate(start.minX, end.minX, at: progress),
               y: interpolate(start.minY, end.minY, at: progress),
               width: interpolate(start.width, end.width, at: progress),
               height: interpolate(start.height, end.height, at: progress))
    }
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
