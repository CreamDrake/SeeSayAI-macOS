import Foundation
import UniformTypeIdentifiers
import ImageIO

struct DroppedAttachmentInput: Sendable {
    let url: URL
    let ownsTemporaryFile: Bool
}

enum AttachmentDropFailure: LocalizedError {
    case unreadable, unsupported, tooLarge
    var errorDescription: String? {
        switch self {
        case .unreadable: return "无法读取拖入的附件，请从 Finder 选择原文件后重试。"
        case .unsupported: return "这个拖放项目不是可读取的本地文件或图片。"
        case .tooLarge: return "拖入的图片超过 50 MB，请选择较小的图片。"
        }
    }
}

@MainActor
enum DroppedAttachmentLoader {
    static let acceptedTypeIdentifiers = [UTType.fileURL.identifier, UTType.image.identifier,
        UTType.png.identifier, UTType.jpeg.identifier, UTType.tiff.identifier, UTType.gif.identifier,
        UTType.heic.identifier, UTType.bmp.identifier, UTType.webP.identifier]

    private static func imageType(_ provider: NSItemProvider) -> String? {
        let known = Set(acceptedTypeIdentifiers.dropFirst())
        return provider.registeredTypeIdentifiers.first { known.contains($0) || UTType($0)?.conforms(to: .image) == true }
    }
    static func accepts(_ provider: NSItemProvider) -> Bool {
        provider.registeredTypeIdentifiers.contains(UTType.fileURL.identifier)
        || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        || imageType(provider) != nil
    }

    static func load(_ provider: NSItemProvider, into directory: URL) async throws -> DroppedAttachmentInput {
        if provider.registeredTypeIdentifiers.contains(UTType.fileURL.identifier) || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL?
            if provider.canLoadObject(ofClass: NSURL.self) {
                url = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                        continuation.resume(returning: localURL(from: object))
                    }
                }
            } else {
                let data: Data? = await withCheckedContinuation { continuation in
                    _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                        continuation.resume(returning: data)
                    }
                }
                url = localURL(from: data)
            }
            if let url { return DroppedAttachmentInput(url: url, ownsTemporaryFile: false) }
        }
        guard let type = imageType(provider) else { throw AttachmentDropFailure.unsupported }
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier: type) { data, error in
                if let error { continuation.resume(throwing: error) }
                else if let data { continuation.resume(returning: data) }
                else { continuation.resume(throwing: AttachmentDropFailure.unreadable) }
            }
        }
        guard data.count <= 50 * 1024 * 1024 else { throw AttachmentDropFailure.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let identifier = CGImageSourceGetType(source) as String? else { throw AttachmentDropFailure.unsupported }
        let ext = UTType(identifier)?.preferredFilenameExtension ?? "png"
        let name = imageFileName(suggested: provider.suggestedName, extension: ext)
        let container = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        let url = container.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic) }
        catch { try? FileManager.default.removeItem(at: container); throw error }
        return DroppedAttachmentInput(url: url, ownsTemporaryFile: true)
    }

    nonisolated static func localURL(from item: Any?) -> URL? {
        let candidate: URL?
        if let url = item as? URL { candidate = url }
        else if let data = item as? Data { candidate = URL(dataRepresentation: data, relativeTo: nil) }
        else if let string = item as? String { candidate = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) }
        else { candidate = nil }
        guard let candidate, candidate.isFileURL else { return nil }
        return candidate
    }

    nonisolated static func imageFileName(suggested: String?, extension ext: String) -> String {
        let component = ((suggested ?? "") as NSString).lastPathComponent
        let stem = (component as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeStem = String(stem.prefix(160))
        return (safeStem.isEmpty || safeStem == "." || safeStem == ".." ? "拖入图片" : safeStem) + "." + ext
    }

    static func discardIfOwned(_ input: DroppedAttachmentInput) {
        guard input.ownsTemporaryFile else { return }
        try? FileManager.default.removeItem(at: input.url.deletingLastPathComponent())
    }
}
