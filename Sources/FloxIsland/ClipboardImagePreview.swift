import AppKit
import QuartzCore

@MainActor
final class ClipboardImagePreview {
    private(set) var window: NSPanel?
    private weak var parent: NSPanel?
    private var source = CGRect.zero

    func show(_ url: URL, from thumbnail: CGRect, over island: NSPanel) {
        guard let image = NSImage(contentsOf: url),
              let screen = island.screen ?? NSScreen.main,
              let target = Self.expandedFrame(imageSize: image.size, thumbnail: thumbnail, visible: screen.visibleFrame)
        else { return }

        dismiss(animated: false, restoreFocus: false)
        parent = island
        source = thumbnail
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let preview = IslandPanel(contentRect: animate ? thumbnail : target,
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        preview.title = "Görsel önizleme"
        preview.level = island.level + 1
        preview.collectionBehavior = island.collectionBehavior
        preview.animationBehavior = .none
        preview.isMovable = false
        preview.hidesOnDeactivate = false
        preview.isOpaque = false
        preview.backgroundColor = .clear
        preview.hasShadow = true

        let imageView = NSImageView(image: image)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor(white: 0.08, alpha: 1).cgColor
        imageView.layer?.cornerRadius = 12
        imageView.layer?.masksToBounds = true
        imageView.setAccessibilityLabel("Pano görseli")
        preview.contentView = imageView
        window = preview
        preview.makeKeyAndOrderFront(nil)
        preview.orderFrontRegardless()
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                preview.animator().setFrame(target, display: true)
            }
        }
    }

    func dismiss(animated: Bool = true, restoreFocus: Bool = true) {
        guard let preview = window else { return }
        window = nil
        if restoreFocus, preview.isKeyWindow { parent?.makeKey() }
        parent = nil
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            preview.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            preview.animator().setFrame(source, display: true)
        } completionHandler: {
            preview.orderOut(nil)
        }
    }

    nonisolated static func expandedFrame(imageSize: CGSize, thumbnail: CGRect, visible: CGRect) -> CGRect? {
        let area = visible.insetBy(dx: 24, dy: 16)
        guard imageSize.width > 0, imageSize.height > 0, area.width > 0, area.height > 0 else { return nil }
        let scale = min(area.width * 0.90 / imageSize.width, area.height * 0.90 / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let x = min(max(thumbnail.midX - size.width / 2, area.minX), area.maxX - size.width)
        let y = min(max(thumbnail.midY - size.height / 2, area.minY), area.maxY - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
