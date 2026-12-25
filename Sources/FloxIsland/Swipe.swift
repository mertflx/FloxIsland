import Foundation

// Turns one two-finger trackpad gesture into at most one step.
struct SwipeTracker {
    enum Direction: Equatable { case next, previous }
    static let threshold: CGFloat = 34

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var fired = false
    private(set) var horizontal = false

    mutating func begin() { self = SwipeTracker() }

    // Pass deltas as the fingers moved: negative x means the fingers went left.
    mutating func move(x dx: CGFloat, y dy: CGFloat) -> Direction? {
        x += dx
        y += dy
        if !horizontal, abs(x) > 6, abs(x) > abs(y) * 1.6 { horizontal = true }
        guard horizontal, !fired, abs(x) >= Self.threshold else { return nil }
        fired = true
        return x < 0 ? .next : .previous
    }
}
