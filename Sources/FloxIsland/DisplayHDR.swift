import AppKit
import Darwin
import MetalKit

enum DisplayHDR {
    private typealias Query = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Change = @convention(c) (CGDirectDisplayID, Bool) -> Void
    private static let library = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY)
    private static let support = address("CoreDisplay_Display_SupportsHDRMode").map { unsafeBitCast($0, to: Query.self) }
    private static let enabled = address("CoreDisplay_Display_IsHDRModeEnabled").map { unsafeBitCast($0, to: Query.self) }
    private static let change = address("CoreDisplay_Display_SetHDRModeEnabled").map { unsafeBitCast($0, to: Change.self) }

    private static func address(_ name: String) -> UnsafeMutableRawPointer? {
        library.flatMap { dlsym($0, name) }
    }

    static func state(_ id: CGDirectDisplayID) -> Bool? {
        guard support?(id) == true, change != nil else { return nil }
        return enabled?(id)
    }

    static func set(_ active: Bool, on id: CGDirectDisplayID) {
        if state(id) != nil { change?(id, active) }
    }
}

@MainActor
final class DisplayHeadroom: NSObject, MTKViewDelegate {
    private let window: NSWindow
    private let surface: MTKView
    private let commands: MTLCommandQueue

    init?(screen: NSScreen) {
        let headroom = screen.maximumPotentialExtendedDynamicRangeColorComponentValue
        guard headroom > 1.15, let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        commands = queue
        let corner = NSRect(x: screen.frame.maxX - 1, y: screen.frame.minY, width: 1, height: 1)
        window = NSWindow(contentRect: corner, styleMask: [.borderless], backing: .buffered, defer: false)
        surface = MTKView(frame: NSRect(x: 0, y: 0, width: 1, height: 1), device: device)
        super.init()
        surface.colorPixelFormat = .rgba16Float
        surface.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        let gain = min(1.6, Double(headroom))
        surface.clearColor = MTLClearColorMake(gain, gain, gain, 1)
        (surface.layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = true
        surface.delegate = self
        surface.isPaused = true
        window.isReleasedWhenClosed = false
        window.contentView = surface
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.level = .statusBar - 2
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.orderFrontRegardless()
        surface.draw()
    }

    func update(screen: NSScreen) {
        window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 1, y: screen.frame.minY))
    }

    func stop() { window.close() }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        if let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
           let buffer = commands.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) {
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
