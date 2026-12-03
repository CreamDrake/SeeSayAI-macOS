import Foundation
import CoreGraphics

enum PDFThumbnailRenderer {
    nonisolated static func firstPage(at url: URL) -> CGImage? {
        guard let document = CGPDFDocument(url as CFURL), document.isUnlocked,
              let page = document.page(at: 1) else { return nil }
        let box = page.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let rotation = ((page.rotationAngle % 360) + 360) % 360
        let swapped = rotation == 90 || rotation == 270
        let size = CGSize(width: swapped ? box.height : box.width, height: swapped ? box.width : box.height)
        let scale = min(800 / size.width, 1000 / size.height, 2)
        let width = max(1,Int(ceil(size.width * scale))), height = max(1,Int(ceil(size.height * scale)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(bounds)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
