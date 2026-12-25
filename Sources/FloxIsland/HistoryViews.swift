import AppKit
import SwiftUI
import ImageIO

private struct RowActions: View {
    let pinned: Bool
    let togglePin: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: togglePin) {
                Image(systemName: pinned ? "pin.fill" : "pin").frame(width: 22, height: 26)
                    .foregroundStyle(pinned ? Color.yellow : .white.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityLabel(pinned ? "Sabitlemeyi kaldır" : "Sabitle")
            }
            .help(pinned ? "Sabitlemeyi kaldır" : "Sabitle")
            Button(action: delete) {
                Image(systemName: "trash").frame(width: 22, height: 26)
                    .foregroundStyle(.white.opacity(0.4)).accessibilityLabel("Sil")
            }
            .help("Sil")
        }
        .font(.system(size: 11, weight: .medium))
        .buttonStyle(IslandButtonStyle(bare: true))
    }
}

struct NotesView: View {
    @ObservedObject var history: History
    @ObservedObject var preferences: IslandPreferences
    let cornerRadius: CGFloat
    let openSettings: () -> Void

    @ViewState private var showHistory: Bool = false
    @ViewState private var query: String = ""
    @ViewState private var copyFeedback: String?
    private static let copyFailure = "Not kopyalanamadı"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    withAnimation(IslandMotion.page) { showHistory.toggle() }
                    copyFeedback = nil
                } label: {
                    Label(showHistory ? "Nota dön" : "Geçmiş (\(history.notes.count))",
                          systemImage: showHistory ? "chevron.left" : "clock")
                }
                Spacer()
                if !showHistory {
                    copyButton(history.draft)
                }
                Button(action: openSettings) {
                    Image(systemName: "gearshape").accessibilityLabel("Ayarlar")
                }
                .help("Ayarlar")
                Button {
                    history.newNote()
                    showHistory = false
                } label: {
                    Image(systemName: "square.and.pencil").accessibilityLabel("Yeni not")
                }
                .help("Yeni not")
            }
            .padding(.horizontal, 4)
            .foregroundStyle(.white.opacity(0.65))
            .font(.system(size: 12))
            .buttonStyle(IslandButtonStyle())

            if showHistory {
                IslandSearchField(prompt: "Notlarda ara", text: $query)
                ScrollView {
                    let matches = history.notes.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
                    let filtered = matches.filter { $0.pinned == true } + matches.filter { $0.pinned != true }
                    LazyVStack(spacing: 6) {
                        if filtered.isEmpty { IslandMessage(text: "Gösterilecek not yok.") }
                        ForEach(filtered) { note in
                            HStack(spacing: 7) {
                                Button {
                                    history.openNote(note)
                                    showHistory = false
                                    copyFeedback = nil
                                } label: {
                                    HStack {
                                        Text(note.text.listPreview).lineLimit(2)
                                        Spacer()
                                        Text(note.updated, format: .dateTime.day().month())
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(11)
                                    .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(IslandButtonStyle(bare: true))
                                copyButton(note)
                                RowActions(pinned: note.pinned == true, togglePin: { history.togglePin(note) },
                                           delete: { history.delete(note) })
                            }
                        }
                    }
                }
                if history.deletedNote != nil {
                    HStack {
                        IslandMessage(text: "Not silindi.")
                        Button("Geri al", action: history.restoreDeletedNote).buttonStyle(IslandButtonStyle())
                    }
                }
            } else {
                ZStack(alignment: .topLeading) {
                    NoteBodyEditor(noteID: history.draft.id,
                                   text: Binding(get: { history.draft.text }, set: history.setDraft),
                                   font: preferences.noteFont.font(size: preferences.noteSize),
                                   lineSpacing: preferences.noteSpacing)
                    if history.draft.text.isEmpty {
                        Text("Not yaz…")
                            .font(Font(preferences.noteFont.font(size: preferences.noteSize)))
                            .foregroundStyle(.white.opacity(0.36))
                            .padding(.top, 21).padding(.leading, 23)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            if let error = history.error { IslandMessage(text: error) }
        }
        .animation(IslandMotion.page, value: history.notes.map(\.id))
        .overlay(alignment: .bottom) {
            ZStack {
                if let copyFeedback { IslandToast(text: copyFeedback, success: copyFeedback != Self.copyFailure).padding(.bottom, 12) }
            }
            .animation(IslandMotion.activity, value: copyFeedback)
        }
        .task(id: copyFeedback) {
            guard copyFeedback != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copyFeedback = nil
        }
    }

    private func copyButton(_ note: Note) -> some View {
        Button {
            copyFeedback = history.copyNote(note) ? "Kopyalandı" : Self.copyFailure
        } label: {
            Image(systemName: "doc.on.doc").accessibilityLabel("Notu kopyala")
        }
        .buttonStyle(IslandButtonStyle())
        .help("Notu kopyala")
        .disabled(note.text.isEmpty)
    }
}

final class NoteTextView: NSTextView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func handleSelectionShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers == .command || modifiers == .control,
              event.charactersIgnoringModifiers?.lowercased() == "a" else { return false }
        selectAll(nil)
        return true
    }
}

private struct NoteBodyEditor: NSViewRepresentable {
    let noteID: UUID
    @Binding var text: String
    let font: NSFont
    let lineSpacing: Double

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false

        let editor = NoteTextView(frame: scroll.bounds)
        editor.autoresizingMask = [.width]
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.heightTracksTextView = false
        editor.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainerInset = NSSize(width: 18, height: 20)
        editor.drawsBackground = false
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        applyTypography(to: editor)
        editor.textColor = NSColor(white: 0.92, alpha: 1)
        editor.insertionPointColor = .white
        editor.string = text
        editor.setAccessibilityLabel("Hızlı not")
        editor.delegate = context.coordinator
        scroll.documentView = editor
        DispatchQueue.main.async { editor.window?.makeFirstResponder(editor) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let previous = context.coordinator.view
        context.coordinator.view = self
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != text {
            editor.string = text
            applyTypography(to: editor)
        }
        if previous.font != font || previous.lineSpacing != lineSpacing { applyTypography(to: editor) }
        if noteID != previous.noteID {
            editor.undoManager?.removeAllActions()
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            scroll.contentView.scroll(to: .zero)
            editor.window?.makeFirstResponder(editor)
        }
    }

    private func applyTypography(to editor: NSTextView) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        editor.font = font
        editor.defaultParagraphStyle = paragraph
        let updates: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph]
        if let storage = editor.textStorage, storage.length > 0 {
            storage.addAttributes(updates, range: NSRange(location: 0, length: storage.length))
        }
        editor.typingAttributes.merge(updates) { _, new in new }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var view: NoteBodyEditor

        init(_ view: NoteBodyEditor) { self.view = view }

        func textDidChange(_ notification: Notification) {
            if let editor = notification.object as? NSTextView, view.text != editor.string {
                view.text = editor.string
            }
        }
    }
}

struct ClipboardView: View {
    @ObservedObject var history: History
    let previewTargets: ClipboardPreviewTargets
    let openPreview: (URL) -> Void
    @AppStorage("clipboardAlbum") private var album = false
    @ViewState private var query: String = ""
    @ViewState private var showingClear: Bool = false
    @ViewState private var feedback: String?
    private static let copyFailure = "Bu öğe panoya yazılamadı"

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 7) {
                IslandSegment(options: [(false, "Metin \(count(.text))/100", "text.alignleft"),
                                        (true, "Görsel \(count(.image))/10", "photo.on.rectangle")], selection: album) {
                    album = $0
                    feedback = nil
                }
                Spacer(minLength: 0)
                IslandMenu(icon: "ellipsis", title: "Pano ayarları") {
                    Button(history.captureEnabled ? "Kaydı duraklat" : "Kaydı sürdür") {
                        history.setCapture(!history.captureEnabled)
                    }
                    Button("Geçmişi temizle", role: .destructive) { showingClear = true }
                        .disabled(history.clipboard.isEmpty)
                }
            }
            if !album {
                IslandSearchField(prompt: "Kopyalanan metinlerde ara", text: $query)
            }
            if history.clipboardAccessDenied {
                IslandMessage(text: "Pano erişimini Sistem Ayarları → Gizlilik ve Güvenlik → Pano bölümünde etkinleştirin.")
            } else if !history.captureEnabled {
                IslandMessage(text: "Pano kaydı duraklatıldı.")
            }
            if let message = history.error { IslandMessage(text: message) }

            ScrollViewReader { scroll in
                ScrollView {
                    if album { images }
                    else { texts }
                }
                .id(album)
                .background {
                    ClipboardPreviewRegion { previewTargets.viewport = $0 }
                }
                .islandScroll()
                .onChange(of: history.clipboard.first(where: { $0.kind == .image })?.date) {
                    if album { scroll.scrollTo("newest-images", anchor: .top) }
                }
            }
        }
        // Overlaid so the list does not shift under the pointer after a click.
        .overlay(alignment: .bottom) {
            ZStack { if let feedback { IslandToast(text: feedback, success: feedback != Self.copyFailure) } }
                .animation(IslandMotion.activity, value: feedback)
        }
        .task(id: feedback) {
            guard feedback != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            feedback = nil
        }
        .confirmationDialog("Pano geçmişi temizlensin mi?", isPresented: $showingClear) {
            Button("Temizle", role: .destructive) { history.clearClipboard() }
        } message: {
            Text("Sabitlenen öğeler kalır.")
        }
    }

    private var texts: some View {
        let matches = history.clipboard.filter {
            $0.kind == .text && (query.isEmpty || $0.text?.localizedCaseInsensitiveContains(query) == true)
        }
        let items = matches.filter { $0.pinned == true } + matches.filter { $0.pinned != true }
        return LazyVStack(spacing: 7) {
            if items.isEmpty {
                IslandMessage(text: query.isEmpty ? "Kopyaladığın metinler burada görünür." : "Aramayla eşleşen metin yok.")
            }
            ForEach(items) { item in
                HStack(spacing: 5) {
                    Button { copy(item) } label: {
                        HStack(spacing: 12) {
                            Text((item.text ?? "").listPreview).lineLimit(2)
                            Spacer()
                            Image(systemName: "doc.on.doc").foregroundStyle(IslandStyle.secondary)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                        .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
                    }
                    .buttonStyle(IslandButtonStyle(bare: true))
                    .help("Panoya kopyala")
                    RowActions(pinned: item.pinned == true, togglePin: { history.togglePin(item) }, delete: { history.delete(item) })
                }
                .transition(.islandItem)
            }
        }
        .animation(IslandMotion.page, value: items.map(\.id))
    }

    private var images: some View {
        let all = history.clipboard.filter { $0.kind == .image }
        let items = all.filter { $0.pinned == true } + all.filter { $0.pinned != true }
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0).id("newest-images").accessibilityHidden(true)
            if items.isEmpty {
                IslandMessage(text: "Shottr’dan veya başka bir uygulamadan panoya kopyaladığın görseller burada görünür.")
            } else {
                ClipboardMasonry {
                    ForEach(items) { item in
                        let file = history.imageFile(for: item.id)
                        ClipboardAlbumTile(item: item, file: file) { copy(item) }
                            .background {
                                ClipboardPreviewRegion { previewTargets.register($0, for: file) }
                            }
                            .contextMenu {
                                Button("Hızlı Bakış") { openPreview(file) }
                                Button(item.pinned == true ? "Sabitlemeyi kaldır" : "Sabitle") { history.togglePin(item) }
                                Button("Sil", role: .destructive) { history.delete(item) }
                            }
                            .overlay(alignment: .topTrailing) {
                                if item.pinned == true {
                                    Image(systemName: "pin.fill").font(.system(size: 10)).padding(6)
                                        .background(.black.opacity(0.6), in: Circle()).padding(5)
                                        .allowsHitTesting(false).accessibilityHidden(true)
                                }
                            }
                            .accessibilityAction(named: Text("Hızlı Bakış")) { openPreview(file) }
                    }
                }
            }
        }
    }

    private func count(_ kind: ClipboardEntry.Kind) -> Int {
        history.clipboard.filter { $0.kind == kind && $0.pinned != true }.count
    }

    private func copy(_ entry: ClipboardEntry) {
        feedback = history.copy(entry) ? "Kopyalandı" : Self.copyFailure
    }
}

@MainActor
final class ClipboardPreviewTargets {
    weak var viewport: NSView?
    private let tiles = NSMapTable<NSURL, NSView>(keyOptions: .strongMemory, valueOptions: .weakMemory)

    func register(_ view: NSView, for file: URL) {
        tiles.setObject(view, forKey: file as NSURL)
    }

    func file(at screenPoint: NSPoint, in window: NSWindow) -> URL? {
        for case let key as NSURL in tiles.keyEnumerator()
            where screenFrame(for: key as URL, in: window)?.contains(screenPoint) == true {
            return key as URL
        }
        return nil
    }

    func screenFrame(for file: URL, in window: NSWindow) -> CGRect? {
        func frame(_ view: NSView?) -> CGRect {
            guard let view, view.window === window, !view.isHiddenOrHasHiddenAncestor else { return .null }
            let clipped = view.bounds.intersection(view.visibleRect)
            guard !clipped.isEmpty else { return .null }
            return window.convertToScreen(view.convert(clipped, to: nil))
        }
        let visibleTile = frame(tiles.object(forKey: file as NSURL)).intersection(frame(viewport))
        return visibleTile.isEmpty ? nil : visibleTile
    }
}

private struct ClipboardPreviewRegion: NSViewRepresentable {
    let register: (NSView) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { register(view) }
}

private struct ClipboardMasonry: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let frames = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let columnWidth = max(1, (width - spacing) / 2)
        var bottoms: [CGFloat] = [0, 0]
        return subviews.map { subview in
            let column = bottoms[0] <= bottoms[1] ? 0 : 1
            let height = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
            let frame = CGRect(x: CGFloat(column) * (columnWidth + spacing), y: bottoms[column],
                               width: columnWidth, height: height)
            bottoms[column] = frame.maxY + spacing
            return frame
        }
    }
}

private struct ClipboardAlbumTile: View {
    let item: ClipboardEntry
    let file: URL
    let copy: () -> Void

    @ViewState private var preview: AlbumPreview?
    @ViewState private var hover = false
    @ViewState private var showsDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: copy) {
            Group {
                if let image = preview?.image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    Color.clear.frame(height: 68)
                }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottomLeading) {
                if showsDetails, let preview {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(preview.width) × \(preview.height) px · \(preview.bytes.formatted(.byteCount(style: .file)))")
                            .fontWeight(.semibold)
                        Text(item.date.formatted(.dateTime.day().month().hour().minute()))
                            .foregroundStyle(.white.opacity(0.74))
                    }
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.black.opacity(0.8))
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandButtonStyle(bare: true))
        .accessibilityLabel("Görseli panoya kopyala")
        .accessibilityValue(preview.map { "\($0.width) × \($0.height) piksel" } ?? "")
        .accessibilityHint("Space ile Hızlı Bakış")
        .onHover { hover = $0 }
        .task(id: hover) {
            if hover {
                try? await Task.sleep(for: .milliseconds(620))
                guard !Task.isCancelled else { return }
            }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { showsDetails = hover }
        }
        .task(id: file) { preview = await Task.detached(priority: .utility) { AlbumPreview.load(file) }.value }
    }
}

private struct AlbumPreview: Sendable {
    let image: CGImage
    let width: Int
    let height: Int
    let bytes: Int64

    static func load(_ file: URL) -> Self? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 400
              ] as CFDictionary) else { return nil }
        let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return Self(image: thumb, width: width, height: height, bytes: Int64(bytes))
    }
}
