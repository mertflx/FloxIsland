import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
}

// Holds references. Removing an item never touches the file itself.
@MainActor
final class Shelf: ObservableObject {
    static let limit = 30
    @Published private(set) var items: [ShelfItem] = []
    private let file: URL

    init(directory: URL) {
        file = directory.appending(path: "shelf.json")
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Data].self, from: data) else { return }
        items = saved.compactMap { bookmark in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
            return ShelfItem(id: UUID(), url: url)
        }
    }

    func add(_ urls: [URL]) {
        let added = urls.filter { url in url.isFileURL && !items.contains { $0.url.standardizedFileURL == url.standardizedFileURL } }
        guard !added.isEmpty else { return }
        items = Array((added.map { ShelfItem(id: UUID(), url: $0) } + items).prefix(Self.limit))
        save()
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func dropMissing() {
        let present = items.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if present != items { items = present; save() }
    }

    func accept(_ providers: [NSItemProvider]) -> Bool {
        let files = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        for provider in files {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in self.add([url]) }
            }
        }
        return !files.isEmpty
    }

    private func save() {
        let bookmarks = items.compactMap { try? $0.url.bookmarkData() }
        try? JSONEncoder().encode(bookmarks).write(to: file, options: .atomic)
    }
}

struct ShelfView: View {
    @ObservedObject var shelf: Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 24))
                    Text("Dosyaları buraya bırak").font(.system(size: 13, weight: .medium))
                    Text("Raf dosyanın yerini hatırlar, kopyasını oluşturmaz.").font(.system(size: 11))
                }
                .foregroundStyle(.white.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(shelf.items) { item in tile(item) }
                    }
                }
                .scrollIndicators(.hidden)
                HStack {
                    Button { airDrop(shelf.items.map(\.url)) } label: {
                        Label("AirDrop", systemImage: "dot.radiowaves.left.and.right")
                    }
                    Spacer()
                    Button("Rafı boşalt", action: shelf.clear)
                }
                .buttonStyle(IslandButtonStyle())
            }
        }
        .onAppear(perform: shelf.dropMissing)
    }

    private func tile(_ item: ShelfItem) -> some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 38, height: 38)
            Text(item.url.lastPathComponent).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            Button { shelf.remove(item) } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
                    .padding(5).accessibilityLabel("\(item.url.lastPathComponent) öğesini raftan kaldır")
            }
            .buttonStyle(IslandButtonStyle(bare: true))
        }
        .contentShape(Rectangle())
        .help(item.url.lastPathComponent)
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .contextMenu {
            Button("Aç") { NSWorkspace.shared.open(item.url) }
            Button("Finder’da göster") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("AirDrop ile gönder") { airDrop([item.url]) }
            Button("Raftan kaldır") { shelf.remove(item) }
        }
    }

    private func airDrop(_ urls: [URL]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { return }
        NSApp.activate()
        service.perform(withItems: urls)
    }
}
