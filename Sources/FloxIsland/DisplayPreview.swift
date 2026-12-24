import AppKit
import AVFoundation
import ScreenCaptureKit

@MainActor
final class DisplayPreview: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var stream: SCStream?
    private var starting = false
    private var generation = 0
    var isShowing: Bool { window != nil }

    func show(source: CGDirectDisplayID, target: NSScreen?) async throws {
        guard !starting else { return }
        stop()
        starting = true
        let request = generation
        defer { starting = false }

        let available = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = available.displays.first(where: { $0.displayID == source }) else {
            throw Command.Failure(message: "Ekran önizlemesi için macOS Ekran Kaydı erişimini kontrol et.")
        }
        guard request == generation else { return }
        let excluded = available.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let settings = SCStreamConfiguration()
        let scale = min(1.0, 1_920 / Double(max(1, display.width)))
        settings.width = max(2, Int(Double(display.width) * scale) / 2 * 2)
        settings.height = max(2, Int(Double(display.height) * scale) / 2 * 2)
        settings.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        settings.queueDepth = 3
        settings.capturesAudio = false
        settings.showsCursor = true

        let surface = NSView()
        surface.wantsLayer = true
        let video = AVSampleBufferDisplayLayer()
        video.videoGravity = .resizeAspect
        video.backgroundColor = CGColor(gray: 0, alpha: 1)
        surface.layer = video

        let preview = target.map {
            NSWindow(contentRect: $0.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        } ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 286),
                      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        preview.contentView = surface
        preview.title = "Flox Island · Ekran önizlemesi"
        preview.level = .floating
        preview.isReleasedWhenClosed = false
        preview.delegate = self
        if target == nil { preview.center() }

        let capture = SCStream(filter: filter, configuration: settings, delegate: nil)
        let output = ScreenVideoOutput(layer: video)
        try capture.addStreamOutput(output, type: .screen, sampleHandlerQueue: .main)
        try await capture.startCapture()
        guard request == generation else { try? await capture.stopCapture(); return }
        videoOutput = output
        stream = capture
        window = preview
        preview.orderFrontRegardless()
    }

    var onClose: (() -> Void)?
    private var videoOutput: ScreenVideoOutput?

    func stop() {
        generation += 1
        let captured = stream
        stream = nil
        videoOutput = nil
        let preview = window
        window = nil
        preview?.delegate = nil
        preview?.close()
        if let captured { Task { try? await captured.stopCapture() } }
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        stop()
        onClose?()
    }
}

private final class ScreenVideoOutput: NSObject, SCStreamOutput {
    let layer: AVSampleBufferDisplayLayer
    init(layer: AVSampleBufferDisplayLayer) { self.layer = layer }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid, buffer.imageBuffer != nil else { return }
        MainActor.assumeIsolated {
            let renderer = layer.sampleBufferRenderer
            if renderer.requiresFlushToResumeDecoding { renderer.flush() }
            if renderer.isReadyForMoreMediaData { renderer.enqueue(buffer) }
        }
    }
}
