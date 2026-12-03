import Foundation
import CoreGraphics

/// Procedural material shared by native surfaces. No wallpaper, bundled texture, or GPU
/// compiler is required. A small lighting buffer is resampled; grains stay vector sharp.
nonisolated enum LiquidSandRenderer {
    enum Role { case panel, answer, input }
    struct Palette {
        let base: SIMD3<Double>, tint: SIMD3<Double>, deep: SIMD3<Double>, white: SIMD3<Double>
        static let light = Palette(base: .init(0.737,0.937,0.851), tint: .init(0.224,0.788,0.643), deep: .init(0.125,0.490,0.459), white: .init(0.949,1,0.976))
        static let dark = Palette(base: .init(0.063,0.149,0.278), tint: .init(0.176,0.424,0.675), deep: .init(0.024,0.059,0.145), white: .init(0.925,0.965,1))
    }
    private struct Grain {
        let a: Double, b: Double, c: Double, d: Double, e: Double
    }
    private static let grains = (0..<7000).map { i in
        let n = UInt64(i * 5 + 190)
        return Grain(a: fraction(n), b: fraction(n+1), c: fraction(n+2), d: fraction(n+3), e: fraction(n+4))
    }
    private static let vortexGrains = (0..<3000).map { i in
        let n = UInt64(i * 7 + 97)
        return Grain(a: fraction(n), b: fraction(n+1), c: fraction(n+2), d: fraction(n+3), e: fraction(n+4))
    }
    static func fraction(_ value: UInt64) -> Double {
        var n = value &+ 0x9e3779b97f4a7c15
        n = (n ^ (n >> 30)) &* 0xbf58476d1ce4e5b9
        n = (n ^ (n >> 27)) &* 0x94d049bb133111eb
        return Double((n ^ (n >> 31)) & 0xffffff) / Double(0xffffff)
    }
    private static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b-a)*t }
    private static func fract(_ n: Double) -> Double { n - floor(n) }
    private static func clamp(_ n: Double) -> Double { min(1,max(0,n)) }
    private static func smooth(_ n: Double) -> Double { n*n*(3-2*n) }

    /// Periodic 3D noise is generated once. Time traverses its third axis continuously;
    /// no random reseeding, flickering frames, repeating bands, or filled ribbons.
    private static let noiseSide = 32
    private static let noise: [Double] = (0..<(32*32*32)).map { fraction(UInt64($0*11+819)) }
    private static func sample(_ x: Double, _ y: Double, _ z: Double) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y)), zi = Int(floor(z))
        let u = smooth(fract(x)), v = smooth(fract(y)), w = smooth(fract(z))
        func at(_ a: Int, _ b: Int, _ c: Int) -> Double { noise[((c & 31)*32 + (b & 31))*32 + (a & 31)] }
        func lerp(_ a: Double,_ b: Double,_ t: Double) -> Double { a+(b-a)*t }
        return lerp(lerp(lerp(at(xi,yi,zi),at(xi+1,yi,zi),u),lerp(at(xi,yi+1,zi),at(xi+1,yi+1,zi),u),v),
                    lerp(lerp(at(xi,yi,zi+1),at(xi+1,yi,zi+1),u),lerp(at(xi,yi+1,zi+1),at(xi+1,yi+1,zi+1),u),v),w)
    }
    private static func fbm(_ x: Double, _ y: Double, _ z: Double) -> Double {
        var p = SIMD3(x,y,z), value = 0.0, amplitude = 0.52
        for _ in 0..<4 {
            value += amplitude*sample(p.x,p.y,p.z)
            p = p*2.03 + SIMD3(3.2,5.7,1.8); amplitude *= 0.48
        }
        return value
    }
    private static func light(_ x: Double, _ y: Double, _ t: Double, _ strength: Double) -> SIMD3<Double> {
        let palette = Palette.light
        var height = 0.0, dx = 0.0, dy = 0.0
        for i in 0..<4 {
            let k = Double(i), qx = x-sin(k*2.4+t*0.29)*0.92, qy = y-cos(k*2.1-t*0.24)*0.67
            let sx = 0.85+0.15*sin(k+t*0.37), sy = 0.67+0.13*cos(k-t*0.31)
            let h = exp(-2.1*(qx*qx/(sx*sx)+qy*qy/(sy*sy)))*(0.23+0.035*sin(t*0.41+k))
            height += h; dx -= 4.2*qx/(sx*sx)*h; dy -= 4.2*qy/(sy*sy)*h
        }
        let a = x*3.1+y*2.4+t*0.82, b = -x*2.6+y*3.8-t*0.63
        height += sin(a)*0.017+cos(b)*0.013
        dx += cos(a)*0.017*3.1+sin(b)*0.013*2.6
        dy += cos(a)*0.017*2.4-sin(b)*0.013*3.8
        let nx = -dx*strength*1.6, ny = -dy*strength*1.6, length = sqrt(nx*nx+ny*ny+1)
        let n = SIMD3(nx/length,ny/length,1/length)
        let diffuse = clamp(n.x * -0.355+n.y * -0.296+n.z*0.888)
        let shine = pow(max(0,n.x * -0.256+n.y * -0.311+n.z*0.915),38)
        let rx = x+n.x*0.23, ry = y+n.y*0.23
        var c = mix(palette.tint,palette.base,clamp(0.35+height*0.6+0.06*sin(rx*3.1+ry*2.4+t*0.21)))
        c = mix(c,palette.deep,(1-diffuse)*0.22)
        let focus = exp(-pow((sqrt(dx*dx+dy*dy)-0.38)/0.10,2))
        return mix(c,palette.white,shine*0.49+pow(1-n.z,2)*0.16+(pow(max(0,sin(rx*2.9+ry*3.5+t*0.24)),12)*0.045+focus*0.18)*strength)
    }
    private static func galaxy(_ x: Double, _ y: Double, _ t: Double, _ strength: Double) -> SIMD3<Double> {
        let p = Palette.dark
        let warp = fbm(x*1.4,y*1.4,t*0.038)
        let cross = y+0.36*x-0.12+0.15*sin(x*1.7+t*0.09)+(warp-0.5)*0.22
        let band = exp(-cross*cross*3.4)
        let volume = fbm(x*2.4+warp,y*2.4-warp,t*0.065)
        let fine = fbm(x*6.4+volume,y*6.4+volume,t*0.045+3)
        let cloud = band*pow(volume,1.5)*(0.64+fine*0.55)
        let dust = exp(-pow((cross+0.08*sin(x*4+t*0.07))/0.085,2))*(0.25+fine*0.65)
        var c = mix(p.deep,p.base,0.46+volume*0.50)+p.tint*cloud*strength*0.57
        c = mix(c,p.white,pow(cloud,1.5)*strength*0.18)
        return mix(c,p.deep,dust*strength*0.30)
    }
    private static func reading(_ x: Double,_ y: Double) -> Double {
        exp(-pow((x-0.30)/0.43,4)-pow((y-0.43)/0.50,4))
    }
    static func draw(in context: CGContext, size: CGSize, time: Double, night: Bool,
                     strength: CGFloat = 1, role: Role = .panel, origin: CGPoint = .zero, sceneSize: CGSize? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        let scene = sceneSize ?? size
        guard scene.width > 0, scene.height > 0 else { return }
        let w = Double(size.width), h = Double(size.height), sw = Double(scene.width), sh = Double(scene.height)
        let denominator = max(180,min(sw,sh)), t = time.truncatingRemainder(dividingBy: 86400)
        let density = Double(strength)*(role == .input ? 1.15 : role == .answer ? 0.44 : 0.83)
        // Lighting varies at a broad scale; a coarse buffer is sufficient. The grain and
        // star layers below are drawn at the backing store's full resolution.
        let columns = max(2, min(256,Int(ceil(w/6)))), rows = max(2,min(120,Int(ceil(h/6))))
        var bytes = [UInt8](repeating:255,count:columns*rows*4)
        let palette = night ? Palette.dark : Palette.light
        for row in 0..<rows {
            let py = (Double(row)+0.5)/Double(rows)*h
            let y = (py+origin.y-sh*0.5)/denominator*2
            for column in 0..<columns {
                let px = (Double(column)+0.5)/Double(columns)*w
                let x = (px+origin.x-sw*0.5)/denominator*2
                var c = night ? galaxy(x,y,t,density) : light(x,y,t,density)
                let read = reading(px/w,py/h)
                if role == .answer {
                    let veil = mix(palette.base,palette.deep,night ? 0.30 : 0)
                    c = mix(c,veil,read*(night ? 0.62 : 0.36)+0.10)
                } else if role == .input { c = mix(c,palette.base,read*(night ? 0.28 : 0.12)) }
                let offset = (row*columns+column)*4
                bytes[offset] = UInt8(clamp(c.x)*255); bytes[offset+1] = UInt8(clamp(c.y)*255); bytes[offset+2] = UInt8(clamp(c.z)*255)
            }
        }
        if let provider = CGDataProvider(data: Data(bytes) as CFData),
           let image = CGImage(width:columns,height:rows,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:columns*4,
                               space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) {
            context.saveGState(); context.interpolationQuality = .high
            // CGContext image rows use a bottom origin; the scene uses the UI's top origin.
            context.translateBy(x:0,y:size.height); context.scaleBy(x:1,y:-1)
            context.draw(image,in:CGRect(origin:.zero,size:size)); context.restoreGState()
        }
        context.saveGState(); context.clip(to:CGRect(origin:.zero,size:size))
        if night { drawStars(in:context,size:size,time:t,role:role,origin:origin,scene:scene,strength:Double(strength)) }
        else { drawSand(in:context,size:size,time:t,role:role,origin:origin,scene:scene,strength:Double(strength)) }
        context.restoreGState()
    }
    private static func drawSand(in c: CGContext,size: CGSize,time: Double,role: Role,origin: CGPoint,scene: CGSize,strength: Double) {
        let sw = Double(scene.width), sh = Double(scene.height), cx = sw*0.5, cy = sh*0.43, spread = sw*0.31
        let count = min(grains.count,max(300,Int(sw*sh*0.0104)))
        for g in grains.prefix(count) {
            let bx = fract(g.a+time*(0.0025+g.c*0.0025))*sw, by = g.b*sh
            let dx = bx-cx, dy = by-cy, weight = exp(-(dx*dx+dy*dy)/(spread*spread))
            let angle = (time*0.035+0.28*sin(time*0.28+g.c*1.2))*weight
            let x = cx+dx*cos(angle)-dy*sin(angle)-origin.x
            let y = cy+dx*sin(angle)+dy*cos(angle)+sin(time*0.35+g.a*8+g.d*3)*4-origin.y
            guard x >= 0, y >= 0, x <= size.width, y <= size.height else { continue }
            let attenuation = role == .answer ? 1-reading(x/size.width,y/size.height)*0.78 : 1
            let a = (0.14+g.e*0.23)*attenuation*min(1,strength)
            let p = g.c > 0.46 ? Palette.light.white : Palette.light.deep
            c.setFillColor(CGColor(red:p.x,green:p.y,blue:p.z,alpha:a))
            let r = 0.22+g.d*0.25
            c.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
        }
    }
    private static func drawStars(in c: CGContext,size: CGSize,time: Double,role: Role,origin: CGPoint,scene: CGSize,strength: Double) {
        for layer in 0..<3 {
            let depth = Double(layer), count = min(520,max(20,Int(scene.width*scene.height/(1200+depth*700))))
            for i in 0..<count {
                let n = UInt64(i*7+layer*819+31), seed = fraction(n+2)
                let x = fract(fraction(n)+time*0.00025*(depth+1))*scene.width-origin.x
                let y = fract(fraction(n+1)+time*0.00012*(depth+1))*scene.height-origin.y
                guard x >= 0, y >= 0, x <= size.width, y <= size.height else { continue }
                let read = role == .answer ? 1-reading(x/size.width,y/size.height)*0.83 : 1
                let r = (0.24+pow(seed,7)*0.72)/(1+depth*0.30)
                let alpha = (0.17+pow(seed,7)*0.59)/(1+depth*0.8)*read*strength
                let p = Palette.dark.white
                c.setFillColor(CGColor(red:p.x,green:p.y,blue:p.z,alpha:alpha))
                c.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
            }
        }
    }
    /// Five-arm inflow is a transient drop affordance, never an upload/AI progress signal.
    static func drawVortex(in c: CGContext,size: CGSize,time: Double,night: Bool,level: Double) {
        guard level > 0.001 else { return }
        let center = CGPoint(x:size.width/2,y:44), reach = min(Double(size.width)*0.48,350)
        c.saveGState()
        // A crisp undercurrent gives mint grains contrast against a light desktop.
        if !night {
            c.addRect(CGRect(origin:.zero,size:size))
            c.addEllipse(in:CGRect(x:center.x-45,y:center.y-45,width:90,height:90))
            c.clip(using:.evenOdd)
            for arm in 0..<5 {
                let path=CGMutablePath()
                for step in 0...100 {
                    let r=48+Double(step)/100*(reach-48)
                    let a=Double(arm)*Double.pi*2/5+time*0.85+2.65*log(r/20)
                    let roundness=max(0.15,min(1,1-(r-48)/155))
                    let p=CGPoint(x:center.x+cos(a)*r,y:center.y+sin(a)*r*roundness)
                    if step==0 { path.move(to:p) } else { path.addLine(to:p) }
                }
                c.addPath(path);c.setStrokeColor(CGColor(red:0.95,green:1,blue:0.98,alpha:level*0.24));c.setLineWidth(2.2);c.strokePath()
                c.addPath(path);c.setStrokeColor(CGColor(red:0.03,green:0.40,blue:0.29,alpha:level*0.38));c.setLineWidth(0.65);c.strokePath()
            }
        }
        for (i,g) in vortexGrains.enumerated() {
            let life = fract(g.a-time*(0.12+g.b*0.06))
            let r = 20+pow(life,0.75)*reach
            let a = Double(i%5)*Double.pi*2/5+time*0.85+2.65*log(r/20)+(g.c-0.5)*0.38
            let roundness = max(0.15,min(1,1-(r-48)/155))
            let dx = cos(a)*r, dy = sin(a)*r*roundness
            guard dx*dx+dy*dy > 45*45 else { continue } // The original orb stays untouched.
            let point = CGPoint(x:center.x+dx,y:center.y+dy), grain = night ? 0.24+g.d*0.34 : 0.34+g.d*0.53
            let alpha = level*min(1,max(0,(350-r)/55))*(0.20+g.e*0.53)
            let p = night ? Palette.dark.white : SIMD3(0.025,0.40,0.29)
            c.setFillColor(CGColor(red:p.x,green:p.y,blue:p.z,alpha:alpha))
            c.fillEllipse(in:CGRect(x:point.x-grain,y:point.y-grain,width:grain*2,height:grain*2))
        }
        c.restoreGState()
    }
}
