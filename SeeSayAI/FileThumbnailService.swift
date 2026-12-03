import AppKit
import QuickLookThumbnailing

@MainActor
final class FileThumbnailService {
    static let shared = FileThumbnailService()
    private struct Job {
        let url: URL
        let scoped: Bool
        let completion: (NSImage?) -> Void
        var request: QLThumbnailGenerator.Request?
        var timer: Task<Void, Never>?
        var work: Task<Void, Never>?
    }
    private var jobs: [UUID: Job] = [:]

    @discardableResult
    func generate(for url: URL, completion: @escaping (NSImage?) -> Void) -> UUID {
        let id = UUID()
        jobs[id] = Job(url: url, scoped: url.startAccessingSecurityScopedResource(), completion: completion)
        jobs[id]?.timer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.finish(id, image: nil)
        }
        if url.pathExtension.lowercased() == "pdf" {
            jobs[id]?.work = Task { @MainActor [weak self] in
                let image = await Task.detached(priority: .utility) { PDFThumbnailRenderer.firstPage(at: url) }.value
                guard !Task.isCancelled else { return }
                self?.finish(id, image: image.map { NSImage(cgImage: $0, size: .zero) })
            }
        } else {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 640, height: 800), scale: 1, representationTypes: .thumbnail)
            request.iconMode = false
            jobs[id]?.request = request
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
                let image = representation?.type == .icon ? nil : representation?.cgImage
                Task { @MainActor [weak self] in
                    self?.finish(id, image: image.map { NSImage(cgImage: $0, size: .zero) })
                }
            }
        }
        return id
    }

    func cancel(_ id: UUID) { finish(id, image: nil, notify: false) }
    func cancelAll() { for id in Array(jobs.keys) { cancel(id) } }
    private func finish(_ id: UUID, image: NSImage?, notify: Bool = true) {
        guard let job = jobs.removeValue(forKey: id) else { return }
        job.timer?.cancel(); job.work?.cancel()
        if let request = job.request { QLThumbnailGenerator.shared.cancel(request) }
        if job.scoped { job.url.stopAccessingSecurityScopedResource() }
        if notify { job.completion(image) }
    }
}
