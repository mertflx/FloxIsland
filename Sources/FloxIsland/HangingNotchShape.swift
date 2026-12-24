import SwiftUI

// Fills only the physical notch beside the menu bar and widens below it, so menu bar icons stay visible.
struct HangingNotchShape: Shape {
    let neckWidth: CGFloat
    let neckHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width > 0, rect.height > 0 else { return path }
        let left = rect.midX - min(neckWidth, rect.width) / 2
        let right = rect.midX + min(neckWidth, rect.width) / 2
        let shoulder = rect.minY + min(neckHeight, rect.height)
        let below = rect.maxY - shoulder
        let hangs = left - rect.minX > 0.5 && below > 0.5
        let outerLeft = hangs ? rect.minX : left
        let outerRight = hangs ? rect.maxX : right
        let bottom = hangs || below > 0.5 ? rect.maxY : shoulder
        let radius = hangs ? min(16, below / 2) : min(10, rect.height / 2)

        path.move(to: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: rect.minY))
        if hangs {
            let corner = min(radius, outerRight - right)
            path.addLine(to: CGPoint(x: right, y: shoulder))
            path.addLine(to: CGPoint(x: outerRight - corner, y: shoulder))
            path.addQuadCurve(to: CGPoint(x: outerRight, y: shoulder + corner), control: CGPoint(x: outerRight, y: shoulder))
        }
        path.addLine(to: CGPoint(x: outerRight, y: bottom - radius))
        path.addQuadCurve(to: CGPoint(x: outerRight - radius, y: bottom), control: CGPoint(x: outerRight, y: bottom))
        path.addLine(to: CGPoint(x: outerLeft + radius, y: bottom))
        path.addQuadCurve(to: CGPoint(x: outerLeft, y: bottom - radius), control: CGPoint(x: outerLeft, y: bottom))
        if hangs {
            let corner = min(radius, left - outerLeft)
            path.addLine(to: CGPoint(x: outerLeft, y: shoulder + corner))
            path.addQuadCurve(to: CGPoint(x: outerLeft + corner, y: shoulder), control: CGPoint(x: outerLeft, y: shoulder))
            path.addLine(to: CGPoint(x: left, y: shoulder))
        }
        path.closeSubpath()
        return path
    }
}
