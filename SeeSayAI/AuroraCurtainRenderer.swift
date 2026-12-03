import Foundation
import CoreGraphics
import CoreText
import Accelerate

/// Refractive glass shell, spherical absorption and animated auroral curtains.
/// Coordinates are top-left based, shared by the live view and exported frames.
enum AuroraCurtainRenderer {
    nonisolated static func draw(in c: CGContext, size: CGSize, time: Double, showWordmark: Bool = true, night: Bool = false) {
        c.saveGState()
        c.scaleBy(x: size.width / 88, y: size.height / 88)
        let bounds = CGRect(x: 0, y: 0, width: 88, height: 88)
        let rgb = CGColorSpaceCreateDeviceRGB()
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
        func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
            CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: stops)!
        }
        c.addEllipse(in: bounds.insetBy(dx: 0.5, dy: 0.5)); c.clip()
        let atmosphere = night ? [color(0.26,0.42,0.65), color(0.055,0.16,0.34), color(0.008,0.025,0.10)] : [color(0.81,0.99,0.90), color(0.20,0.71,0.54), color(0.015,0.26,0.25)]
        c.drawRadialGradient(gradient(atmosphere, [0,0.43,1]), startCenter: CGPoint(x:25,y:18), startRadius:0, endCenter:CGPoint(x:30,y:26), endRadius:71, options:[.drawsAfterEndLocation])
        if night {
            for index in 0..<31 {
                let x = CGFloat((index * 37 + 11) % 83) + 2.5
                let y = CGFloat((index * 53 + 7) % 81) + 3.5
                if (15...73).contains(x) && (30...61).contains(y) { continue }
                let radius: CGFloat = index % 7 == 0 ? 0.52 : 0.25
                let brightness = CGFloat(0.44 + 0.20 * sin(time * 0.42 + Double(index)))
                c.setFillColor(color(1,0.88,0.61,brightness))
                c.fillEllipse(in: CGRect(x:x-radius,y:y-radius,width:radius*2,height:radius*2))
            }
        }
        // Isolate the luminous layer so its fibres soften without blurring the shell or type.
        let glow = CGContext(data: nil, width: 264, height: 264, bitsPerComponent: 8, bytesPerRow: 1056, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        glow.translateBy(x: 0, y: 264); glow.scaleBy(x: 3, y: -3)
        func drawCurtains(_ c: CGContext) {
        for layer in 0..<3 {
            let phase = time * (layer == 0 ? 0.43 : 0.31) + Double(layer)*2.2
            for ray in 0..<90 {
                let u=Double(ray)/89
                let x=CGFloat(-5+u*99)
                let y=CGFloat(50 + sin(u*7.4+phase)*13 + sin(u*18-phase*0.6)*3 + Double(layer)*5)
                let length=CGFloat(20+12*(0.5+0.5*cos(u*8.2-phase)))
                let lean=CGFloat(11*sin(u*5+phase*0.55)-11)
                let strength=CGFloat(0.26+0.45*pow(0.5+0.5*sin(u*27-phase*1.4),2))
                let top=CGPoint(x:x+lean,y:y-length)
                let bottom=CGPoint(x:x,y:y)
                c.saveGState(); c.setBlendMode(.screen)
                c.setLineWidth(layer == 0 ? 3.3 : 2.2)
                c.move(to:top); c.addCurve(to:bottom,control1:CGPoint(x:x+lean*1.4,y:y-length*0.7),control2:CGPoint(x:x-lean*0.2,y:y-length*0.3))
                c.replacePathWithStrokedPath();c.clip()
                let lights = night ? [color(0.98,0.58,0.10,0),color(1,0.69,0.17,strength*0.52),color(1,0.84,0.43,strength*0.92),color(0.94,0.57,0.10,0)] : [color(0.15,0.90,0.72,0),color(0.35,1,0.72,strength*0.52),color(0.83,1,0.91,strength),color(0.1,0.88,0.65,0)]
                c.drawLinearGradient(gradient(lights, [0,0.45,0.85,1]),start:top,end:CGPoint(x:x,y:y+3),options:[])
                c.restoreGState()
            }
        }
        }
        drawCurtains(glow)
        var source = vImage_Buffer(data: glow.data!, height: 264, width: 264, rowBytes: 1056)
        if let blurred = CGContext(data: nil, width: 264, height: 264, bitsPerComponent: 8, bytesPerRow: 1056, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            var destination = vImage_Buffer(data: blurred.data!, height: 264, width: 264, rowBytes: 1056)
            if vImageBoxConvolve_ARGB8888(&source, &destination, nil, 0, 0, 7, 7, nil, vImage_Flags(kvImageEdgeExtend)) == kvImageNoError, let image = blurred.makeImage() {
                c.saveGState(); c.setBlendMode(.screen); c.translateBy(x: 0, y: 88); c.scaleBy(x: 1, y: -1)
                c.draw(image, in: bounds); c.restoreGState()
            }
        }
        // Convex volume and lower-right light refraction.
        let absorption = night ? [color(0.01,0.025,0.08,0),color(0.01,0.025,0.08,0.08),color(0.005,0.012,0.05,0.82)] : [color(0,0.07,0.065,0),color(0,0.09,0.09,0.05),color(0,0.08,0.08,0.72)]
        c.drawRadialGradient(gradient(absorption, [0,0.55,1]), startCenter:CGPoint(x:28,y:21),startRadius:0,endCenter:CGPoint(x:28,y:21),endRadius:68,options:[.drawsAfterEndLocation])
        c.saveGState();c.setBlendMode(.screen)
        c.setStrokeColor(night ? color(0.76,0.83,1,0.64) : color(0.68,1,0.85,0.72));c.setLineWidth(1.2)
        c.move(to:CGPoint(x:19,y:72));c.addCurve(to:CGPoint(x:77,y:44),control1:CGPoint(x:48,y:89),control2:CGPoint(x:80,y:76));c.strokePath()
        c.restoreGState()
        // An off-axis softbox reflection follows the sphere's curvature.
        c.saveGState();c.translateBy(x:26,y:17);c.rotate(by:-0.50)
        c.addEllipse(in:CGRect(x:-15,y:-7,width:35,height:17));c.clip()
        c.drawLinearGradient(gradient([color(1,1,1,0.85),night ? color(0.83,0.90,1,0.05) : color(0.90,1,0.96,0.05)], [0,1]),start:CGPoint(x:0,y:-7),end:CGPoint(x:0,y:10),options:[]);c.restoreGState()
        c.setStrokeColor(night ? color(0.84,0.90,1,0.88) : color(0.94,1,0.97,0.88));c.setLineWidth(1.0);c.strokeEllipse(in:bounds.insetBy(dx:0.8,dy:0.8))
        c.setStrokeColor(night ? color(0.90,0.75,0.43,0.45) : color(0.38,0.79,0.66,0.45));c.setLineWidth(0.6);c.strokeEllipse(in:bounds.insetBy(dx:2.3,dy:2.3))
        let wordmarkShade = night ? [color(0.005,0.02,0.075,0.72),color(0.005,0.02,0.075,0)] : [color(0.015,0.19,0.17,0.48),color(0.015,0.19,0.17,0)]
        c.drawRadialGradient(gradient(wordmarkShade, [0,1]),startCenter:CGPoint(x:44,y:45),startRadius:0,endCenter:CGPoint(x:44,y:45),endRadius:28,options:[])
        if showWordmark {
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 11.2, nil)
        let string = NSAttributedString(string: "SeeSay AI", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(1, 1, 1)
        ])
        let line = CTLineCreateWithAttributedString(string)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 1), blur: 2, color: color(0, 0.05, 0.08, 0.8))
        c.translateBy(x: (88 - width) / 2, y: 39); c.scaleBy(x: 1, y: -1)
        c.textPosition = .zero; CTLineDraw(line, c)
        c.restoreGState()
        }
        c.setStrokeColor(night ? color(1, 0.89, 0.65, 0.96) : color(1, 1, 1, 0.93)); c.setLineWidth(1.4); c.setLineCap(.round)
        let waveCenter: CGFloat = showWordmark ? 53 : 44
        let heights = showWordmark ? [4.0, 8.0, 13.0, 8.0, 4.0] : [8.0, 15.0, 23.0, 15.0, 8.0]
        for (index, height) in heights.enumerated() {
            let x = 44 + CGFloat(index - 2) * 3.4
            c.move(to: CGPoint(x: x, y: waveCenter - height / 2)); c.addLine(to: CGPoint(x: x, y: waveCenter + height / 2)); c.strokePath()
        }
        c.restoreGState()
    }
}
