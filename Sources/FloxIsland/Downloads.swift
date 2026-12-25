import Foundation

// Safari and Chrome publish the progress of files they save to the Downloads folder.
@MainActor
final class DownloadMonitor: ObservableObject {
    // Whole percents, so the island is not laid out again for every packet.
    @Published private(set) var fraction: Double?
    var onFinish: ((URL?) -> Void)?

    private struct Item {
        let progress: Progress
        var url: URL?
    }
    private var items: [ObjectIdentifier: Item] = [:]
    private var subscription: Any?
    private var timer: Timer?

    func setEnabled(_ enabled: Bool) {
        guard enabled != (subscription != nil) else { return }
        guard enabled else {
            subscription.map(Progress.removeSubscriber)
            subscription = nil
            items = [:]
            refresh()
            return
        }
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        subscription = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
            MainActor.assumeIsolated { self?.add(progress) }
            return { [weak self] in MainActor.assumeIsolated { self?.remove(progress) } }
        }
    }

    func add(_ progress: Progress) {
        items[ObjectIdentifier(progress)] = Item(progress: progress)
        refresh()
    }

    func remove(_ progress: Progress) {
        guard var item = items.removeValue(forKey: ObjectIdentifier(progress)) else { return }
        item.url = progress.fileURL ?? item.url
        let finished = !progress.isCancelled && progress.fractionCompleted >= 0.999
        if finished, Self.isDownload(progress) { onFinish?(item.url.map(Self.finalURL)) }
        refresh()
    }

    // The file and its kind arrive shortly after the progress itself, so they are read on every pass.
    func refresh() {
        for (id, item) in items { items[id]?.url = item.progress.fileURL ?? item.url }
        let active = items.values.map(\.progress).filter(Self.isDownload)
        let average = active.isEmpty ? nil : active.map(\.fractionCompleted).reduce(0, +) / Double(active.count)
        let rounded = average.map { (min(1, max(0, $0)) * 100).rounded() / 100 }
        if rounded != fraction { fraction = rounded }

        if items.isEmpty {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private static func isDownload(_ progress: Progress) -> Bool {
        progress.fileOperationKind == .downloading || progress.fileOperationKind == .receiving
    }

    static func finalURL(_ url: URL) -> URL {
        ["crdownload", "download"].contains(url.pathExtension) ? url.deletingPathExtension() : url
    }
}
