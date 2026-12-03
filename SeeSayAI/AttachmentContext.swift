import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import PDFKit

nonisolated final class AttachmentAccess: @unchecked Sendable {
    let url: URL
    private let scoped: Bool
    init(_ url: URL) { self.url = url; scoped = url.startAccessingSecurityScopedResource() }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}
nonisolated struct AIFileInput: Sendable {
    let name: String
    let url: URL?
    var lease: AttachmentAccess? = nil
    var sampleText: String? = nil
}
nonisolated struct PreparedAIContext: Sendable { var parts: [AIContentPart]; var notes: [String] }

enum AttachmentContext {
    nonisolated static func prepare(question: String, files: [AIFileInput]) throws -> PreparedAIContext {
        guard files.count <= 12 else {
            throw AIError.context("本次最多发送 12 个附件。请删除多余附件后再试。")
        }
        var result = PreparedAIContext(parts: [], notes: [])
        var textCount = 0, imageCount = 0
        func text(_ content: String) throws {
            textCount += content.count
            guard textCount <= 120_000 else { throw AIError.context("资料文字超过本次 12 万字符限制。请减少附件或拆分文档。") }
            result.parts.append(.text(content))
        }
        func image(_ cgImage: CGImage) throws {
            imageCount += 1
            guard imageCount <= 12 else { throw AIError.context("本次资料包含超过 12 张图片／PDF 页面。请减少附件后发送。") }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw AIError.context("无法准备图片。") }
            CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw AIError.context("无法编码图片。") }
            result.parts.append(.image("data:image/jpeg;base64," + (data as Data).base64EncodedString()))
        }
        // Keep user-selected attachment order explicit.
        if !files.isEmpty {
            let manifest = files.enumerated().map { index, file in
                "\(index + 1). \(file.name)"
            }.joined(separator: "\n")

            try text(
                "本次附件清单（按添加顺序，共 \(files.count) 个）：\n"
                + manifest
            )

            result.notes.append(
                "附件顺序：" + files.map(\.name).joined(separator: " → ")
            )
        }

        for (index, file) in files.enumerated() {
            try Task.checkCancellation()

            try text(
                "[附件 \(index + 1)/\(files.count)：\(file.name)]"
            )

            if let sample = file.sampleText { try text("演示资料「\(file.name)」\n\(sample)"); continue }
            guard let url = file.url else { throw AIError.context("无法访问「\(file.name)」，请重新添加。") }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, (values.fileSize ?? 0) <= 50 * 1024 * 1024 else { throw AIError.context("「\(file.name)」不存在、不是普通文件或超过 50 MB，请重新添加。") }
            let ext = url.pathExtension.lowercased()
            let family = AttachmentFileType.resolve(file.name).family
            if family == .image || (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0,
                    [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1800, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else {
                    throw AIError.context("无法解码图片「\(file.name)」，请转为 PNG 或 JPEG。")
                }
                try text("图片「\(file.name)」\(ext == "gif" ? "（仅首帧）" : "")")
                try image(cgImage)
                result.notes.append("\(file.name)：图片最长边 1800 px\(ext == "gif" ? "，仅首帧" : "")")
            } else if family == .pdf {
                guard let pdf = PDFDocument(url: url), !pdf.isLocked, let cgPDF = CGPDFDocument(url as CFURL), cgPDF.isUnlocked else { throw AIError.context("「\(file.name)」已加密或无法读取，请提供未加密 PDF。") }
                let pages = min(pdf.pageCount, 20)
                var extracted = ""
                for index in 0..<pages {
                    try Task.checkCancellation()
                    if let value = pdf.page(at: index)?.string, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        extracted += "\n第 \(index + 1) 页\n" + value
                        guard extracted.count <= 100_000 else { throw AIError.context("「\(file.name)」文字过多，请拆分后发送。") }
                    }
                }
                let visualPages = min(pdf.pageCount, 3)
                guard pages > 0 else { throw AIError.context("「\(file.name)」没有可读取页面。") }
                let note = "\(file.name)：前 \(pages)/\(pdf.pageCount) 页可提取文字；前 \(visualPages) 页图像。扫描页在图像范围外的内容未读取。"
                result.notes.append(note)
                try text("PDF「\(file.name)」\n读取范围：\(note)\n提取文字：\n\(extracted.isEmpty ? "未提取到文字，使用下列页面图像。" : extracted)")
                for index in 1...visualPages {
                    guard let page = cgPDF.page(at: index), let cgImage = renderPDF(page) else { throw AIError.context("无法渲染「\(file.name)」第 \(index) 页。") }
                    try text("「\(file.name)」第 \(index) 页图像")
                    try image(cgImage)
                }
            } else if ["docx", "docm", "dotx", "dotm", "xlsx", "xlsm", "xltx", "pptx", "pptm", "ppsx"].contains(ext) {
                let data = try Data(contentsOf: url)
                let value = try OfficeTextReader.text(data: data, extension: ext).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { throw AIError.context("「\(file.name)」未提取到文字，请转为 PDF 或截图。") }
                try text("文档「\(file.name)」的文字内容（不含图片、图表或嵌入对象）：\n\(value)")
                result.notes.append("\(file.name)：文字／单元格内容；不含图片与嵌入对象")
            } else if [.text,.markdown,.code,.script,.json,.xml,.yaml,.configuration,.notebook].contains(family) || ["csv","tsv","tab"].contains(ext) {
                let data = try Data(contentsOf: url)
                guard data.count <= 2 * 1024 * 1024, let value = plainText(data), !value.isEmpty else { throw AIError.context("「\(file.name)」不是可读取的文本，或超过 2 MB 文本解析限制。请转为 PDF 或拆分。") }
                try text("文件「\(file.name)」：\n\(value)")
                result.notes.append("\(file.name)：文本内容")
            } else {
                throw AIError.context("「\(file.name)」可作为附件预览，当前不能可靠解析其内容。请移除此附件，或转换为 PDF、图片、DOCX、XLSX、PPTX／文本后发送；本次未发送任何资料。")
            }
        }
        try text("用户的问题：\n" + question)
        return result
    }
    private nonisolated static func plainText(_ data: Data) -> String? {
        if data.starts(with: [0xFF,0xFE]) || data.starts(with: [0xFE,0xFF]) { return String(data: data, encoding: .utf16) }
        guard !data.contains(0) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    private nonisolated static func renderPDF(_ page: CGPDFPage) -> CGImage? {
        let box = page.getBoxRect(.cropBox), rotation = ((page.rotationAngle % 360) + 360) % 360
        let width = rotation == 90 || rotation == 270 ? box.height : box.width
        let height = rotation == 90 || rotation == 270 ? box.width : box.height
        guard width > 0, height > 0 else { return nil }
        let scale = min(1600 / max(width,height),2), w = max(1,Int(ceil(width * scale))), h = max(1,Int(ceil(height * scale)))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0,y: 0,width: w,height: h)
        context.setFillColor(CGColor(gray: 1,alpha: 1)); context.fill(bounds)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
