import AppKit
import ImageIO
import UniformTypeIdentifiers

// Every action writes a new file beside the original and never changes the original.
enum FileAction: String, CaseIterable, Sendable {
    case shrink, jpeg, pdf, zip

    var title: String {
        switch self {
        case .shrink: "Yarı boyuta küçült"
        case .jpeg: "JPEG’e çevir"
        case .pdf: "PDF’e çevir"
        case .zip: "Sıkıştır"
        }
    }

    var icon: String {
        switch self {
        case .shrink: "arrow.down.right.and.arrow.up.left"
        case .jpeg: "photo"
        case .pdf: "doc.richtext"
        case .zip: "archivebox"
        }
    }

    func accepts(_ urls: [URL]) -> Bool {
        !urls.isEmpty && (self == .zip || urls.allSatisfy(Self.isImage))
    }

    static func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    func run(_ urls: [URL]) async throws -> [URL] {
        guard let first = urls.first else { return [] }
        switch self {
        case .shrink: return try urls.map(Self.shrink)
        case .jpeg: return try urls.map(Self.jpeg)
        case .pdf: return [try Self.pdf(urls, beside: first)]
        case .zip: return [try await Self.zip(urls, beside: first)]
        }
    }

    static func available(_ name: String, _ ext: String, beside url: URL) -> URL {
        let folder = url.deletingLastPathComponent()
        var candidate = folder.appending(path: "\(name).\(ext)")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appending(path: "\(name) \(number).\(ext)")
            number += 1
        }
        return candidate
    }

    private static func name(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

    private static func failure(_ url: URL) -> Command.Failure {
        Command.Failure(message: "\(url.lastPathComponent) işlenemedi.")
    }

    // Applies the camera orientation, which a plain decode leaves to the viewer.
    private static func image(_ url: URL, scale: Double = 1) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, Int((Double(max(width, height)) * scale).rounded()))
              ] as CFDictionary) else { throw failure(url) }
        return image
    }

    private static func save(_ image: CGImage, as type: UTType, to output: URL, source: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil) else {
            throw failure(source)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw failure(source) }
    }

    private static func shrink(_ url: URL) throws -> URL {
        let small = try image(url, scale: 0.5)
        let writable = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        let original = UTType(filenameExtension: url.pathExtension)
        let type = original.flatMap { writable.contains($0.identifier) ? $0 : nil } ?? .png
        let output = available(name(url) + " küçük", type == original ? url.pathExtension : "png", beside: url)
        try save(small, as: type, to: output, source: url)
        return output
    }

    private static func jpeg(_ url: URL) throws -> URL {
        let source = try image(url)
        // JPEG has no transparency, and clear areas would turn black.
        guard let context = CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw failure(url) }
        let area = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(area)
        context.draw(source, in: area)
        guard let flat = context.makeImage() else { throw failure(url) }
        let output = available(name(url), "jpg", beside: url)
        try save(flat, as: .jpeg, to: output, source: url)
        return output
    }

    private static func pdf(_ urls: [URL], beside first: URL) throws -> URL {
        let images = try urls.map { try image($0) }
        let output = available(name(first), "pdf", beside: first)
        guard let context = CGContext(output as CFURL, mediaBox: nil, nil) else { throw failure(first) }
        for image in images {
            // The long side of an A4 page, so photos do not become poster-sized pages.
            let scale = 842 / Double(max(image.width, image.height))
            var page = CGRect(x: 0, y: 0, width: Double(image.width) * scale, height: Double(image.height) * scale)
            context.beginPage(mediaBox: &page)
            context.draw(image, in: page)
            context.endPage()
        }
        context.closePDF()
        return output
    }

    private static func zip(_ urls: [URL], beside first: URL) async throws -> URL {
        let ditto = URL(fileURLWithPath: "/usr/bin/ditto")
        let flags = ["-c", "-k", "--sequesterRsrc"]
        if urls.count == 1 {
            let output = available(name(first), "zip", beside: first)
            _ = try await Command.run(ditto, flags + ["--keepParent", first.path, output.path], timeout: 600)
            return output
        }
        let files = FileManager.default
        let staging = files.temporaryDirectory.appending(path: "flox-zip-\(UUID().uuidString)")
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }
        for url in urls {
            let target = available(name(url), url.pathExtension, beside: staging.appending(path: "x"))
            try files.copyItem(at: url, to: url.pathExtension.isEmpty ? target.deletingPathExtension() : target)
        }
        let output = available("Arşiv", "zip", beside: first)
        _ = try await Command.run(ditto, flags + [staging.path, output.path], timeout: 600)
        return output
    }
}
