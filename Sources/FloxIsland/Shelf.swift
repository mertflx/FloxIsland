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
    @Published private(set) var busy = false
    @Published var message: Message?
    private let file: URL

    struct Message: Equatable {
        let text: String
        let success: Bool
    }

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

    func perform(_ action: FileAction, on urls: [URL]) {
        guard !busy, action.accepts(urls) else { return }
        busy = true
        Task {
            do {
                let results = try await Task.detached(priority: .userInitiated) { try await action.run(urls) }.value
                add(results)
                message = Message(text: results.count == 1 ? results[0].lastPathComponent : "\(results.count) dosya hazır", success: true)
            } catch {
                message = Message(text: error.localizedDescription, success: false)
            }
            busy = false
        }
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
    let targeted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 28))
                        .scaleEffect(targeted ? 1.2 : 1)
                    Text("Dosyaları buraya bırak").font(.system(size: 14, weight: .semibold))
                    Text("Raf dosyanın yerini hatırlar, kopyasını oluşturmaz.").font(.system(size: 11))
                }
                .foregroundStyle(targeted ? Color.blue : IslandStyle.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(targeted ? Color.blue.opacity(0.14) : .white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(targeted ? Color.blue : .white.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                }
                .animation(IslandStyle.select, value: targeted)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                        ForEach(shelf.items) { item in tile(item).transition(.islandItem) }
                    }
                }
                .scrollIndicators(.hidden)
                HStack {
                    Button { airDrop(shelf.items.map(\.url)) } label: {
                        Label("AirDrop", systemImage: "dot.radiowaves.left.and.right")
                    }
                    .buttonStyle(IslandButtonStyle(tint: .blue))
                    let urls = shelf.items.map(\.url)
                    IslandMenu(icon: "wand.and.stars", title: "Tümüne uygula") {
                        ForEach(FileAction.allCases, id: \.self) { action in
                            Button { shelf.perform(action, on: urls) } label: { Label(action.title, systemImage: action.icon) }
                                .disabled(!action.accepts(urls))
                        }
                    }
                    .help("Tümüne uygula")
                    .disabled(shelf.busy)
                    if shelf.busy { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Rafı boşalt", action: shelf.clear)
                }
                .buttonStyle(IslandButtonStyle())
            }
        }
        .animation(IslandMotion.page, value: shelf.items)
        .overlay(alignment: .bottom) {
            ZStack { if let message = shelf.message { IslandToast(text: message.text, success: message.success).padding(.bottom, 40) } }
                .animation(IslandMotion.activity, value: shelf.message)
        }
        .task(id: shelf.message) {
            guard shelf.message != nil else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            shelf.message = nil
        }
        .onAppear(perform: shelf.dropMissing)
    }

    private func tile(_ item: ShelfItem) -> some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 44, height: 44)
            Text(item.url.lastPathComponent).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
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
            Divider()
            ForEach(FileAction.allCases.filter { $0.accepts([item.url]) }, id: \.self) { action in
                Button { shelf.perform(action, on: [item.url]) } label: { Label(action.title, systemImage: action.icon) }
            }
            .disabled(shelf.busy)
            Divider()
            Button("Raftan kaldır") { shelf.remove(item) }
        }
    }

    private func airDrop(_ urls: [URL]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { return }
        NSApp.activate()
        service.perform(withItems: urls)
    }
}
