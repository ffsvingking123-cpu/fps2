import UIKit
import SceneKit
import AVFoundation
import simd

extension UIColor {
    convenience init(hex: Int, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF)/255, green: CGFloat((hex >> 8) & 0xFF)/255, blue: CGFloat(hex & 0xFF)/255, alpha: alpha)
    }
}
private func clampF(_ v: Float, _ lo: Float, _ hi: Float) -> Float { max(lo, min(hi, v)) }
private func dampF(_ c: Float, _ t: Float, _ l: Float, _ dt: Float) -> Float { c + (t - c) * (1 - exp(-l * dt)) }
private func normDiff(_ t: Float, _ c: Float) -> Float {
    var d = t - c; while d > .pi { d -= .pi*2 }; while d < -.pi { d += .pi*2 }; return d
}
private func uQuat(_ f: SIMD3<Float>, _ t: SIMD3<Float>) -> simd_quatf {
    let a = simd_normalize(f), b = simd_normalize(t), d = simd_dot(a, b)
    if d > 0.9999 { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
    if d < -0.9999 {
        var o = simd_cross(SIMD3<Float>(1,0,0), a)
        if simd_length_squared(o) < 0.0001 { o = simd_cross(SIMD3<Float>(0,1,0), a) }
        return simd_quatf(angle: .pi, axis: simd_normalize(o))
    }
    let ax = simd_cross(a, b), s = sqrt((1 + d) * 2)
    return simd_normalize(simd_quatf(ix: ax.x/s, iy: ax.y/s, iz: ax.z/s, r: s*0.5))
}
private func rng32(_ seed: UInt32) -> () -> Float {
    var a = seed
    return { a &+= 0x6D2B79F5; var t = (a ^ (a >> 15)) &* (1 | a); t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t; return Float(t ^ (t >> 14)) / 4294967296.0 }
}
private func u32(_ d: Data, _ o: Int) -> UInt32 {
    guard o + 4 <= d.count else { return 0 }
    return UInt32(d[o]) | (UInt32(d[o+1]) << 8) | (UInt32(d[o+2]) << 16) | (UInt32(d[o+3]) << 24)
}
private func f32(_ d: Data, _ o: Int) -> Float { Float(bitPattern: u32(d, o)) }

enum MapId: String, CaseIterable {
    case shoothouse, desert, warehouse, night_compound
    var name: String { switch self { case .shoothouse: "ลานฝึก CQB"; case .desert: "ฐานทะเลทราย"; case .warehouse: "โกดังสินค้า"; case .night_compound: "ค่ายกลางคืน" } }
    var accent: Int { switch self { case .shoothouse: 0xE06A26; case .desert: 0xC88A2E; case .warehouse: 0x3B7496; case .night_compound: 0xD99B38 } }
}
enum CharacterId: String, CaseIterable {
    case ranger, ghost, nomad, arctic
    var name: String { switch self { case .ranger: "เรนเจอร์"; case .ghost: "โกสต์"; case .nomad: "โนแมด"; case .arctic: "อาร์กติก" } }
    var sleeve: Int { switch self { case .ranger: 0x525A41; case .ghost: 0x23272C; case .nomad: 0xA28863; case .arctic: 0xC4CBD1 } }
    var cuff: Int { switch self { case .ranger: 0x3A4030; case .ghost: 0x16191D; case .nomad: 0x7A6445; case .arctic: 0x7C8791 } }
    var skin: Int { switch self { case .ranger: 0xC99A78; case .ghost: 0xD0A88D; case .nomad: 0xB98462; case .arctic: 0xD9B39A } }
    var glove: Int { switch self { case .ranger: 0x262925; case .ghost: 0x121417; case .nomad: 0x453726; case .arctic: 0x333B44 } }
}
enum WeaponId: String, CaseIterable {
    case rifle, pistol, shotgun, knife
    var label: String { switch self { case .rifle: "M4A1"; case .pistol: "USP"; case .shotgun: "M870"; case .knife: "มีด" } }
    var maxAmmo: Int { switch self { case .rifle: 30; case .pistol: 15; case .shotgun: 8; case .knife: 0 } }
    var reserve: Int { switch self { case .rifle: 120; case .pistol: 60; case .shotgun: 32; case .knife: 0 } }
    var cd: Float { switch self { case .rifle: 0.13; case .pistol: 0.19; case .shotgun: 0.72; case .knife: 0.42 } }
    var reload: Float { switch self { case .rifle: 1.15; case .pistol: 0.85; case .shotgun: 1.45; case .knife: 0 } }
    var dmg: Int { switch self { case .rifle: 22; case .pistol: 20; case .shotgun: 14; case .knife: 55 } }
    var hDmg: Int { switch self { case .rifle: 46; case .pistol: 48; case .shotgun: 24; case .knife: 100 } }
    var pellets: Int { self == .shotgun ? 6 : 1 }
    var spread: Float { switch self { case .rifle: 0.008; case .pistol: 0.005; case .shotgun: 0.055; case .knife: 0 } }
    var recP: Float { switch self { case .rifle: 0.015; case .pistol: 0.018; case .shotgun: 0.052; case .knife: 0 } }
    var recY: Float { switch self { case .rifle: 0.006; case .pistol: 0.004; case .shotgun: 0.018; case .knife: 0 } }
    var adsFov: CGFloat { switch self { case .rifle: 44; case .pistol: 54; case .shotgun: 52; case .knife: 66 } }
    var isAuto: Bool { self == .rifle }
    var isMelee: Bool { self == .knife }
}
enum BotPose: Int { case patrol, idle, tpose }
enum HudControlId: String, CaseIterable { case joystick, weapons, crouch, jump, reload, aim, fire }
struct HudPos: Codable { var x: Float; var y: Float }
struct HudSettings: Codable {
    var scale: Float = 1.0, opacity: Float = 1.0
    var crossStyle: Int = 0, crossColor: Int = 0xFFFFFF
    var showCross = true, showTop = true, showBotHp = true
    var pos: [String: HudPos] = [:]
}
struct GfxSettings: Codable { var preset: Int = 1; var scale: Float = 1.5; var shadows = true; var shadowSize: Int = 1024 }
struct LoadoutData: Codable { var map = MapId.shoothouse.rawValue, char = CharacterId.ranger.rawValue, wep = WeaponId.rifle.rawValue; var bots = 2 }
struct Collider { var minX, maxX, minZ, maxZ, maxY: Float }
struct MapTheme { var sky: Int; var hemi: CGFloat; var keyCol: Int; var keyInt: CGFloat; var keyPos: SCNVector3; var rimCol: Int; var rimInt: CGFloat; var ground: Int; var night: Bool }
struct MapData { var id: MapId; var root: SCNNode; var theme: MapTheme; var cols: [Collider]; var wps: [(Float, Float)]; var spawns: [(Float, Float, Float)]; var half: Float }

private func collide(_ p: inout SIMD3<Float>, _ r: Float, _ cols: [Collider], _ half: Float) {
    for c in cols {
        let dx = p.x - max(c.minX, min(p.x, c.maxX)), dz = p.z - max(c.minZ, min(p.z, c.maxZ)), d2 = dx*dx + dz*dz
        if d2 < r*r {
            if d2 > 0.00001 { let d = sqrt(d2), k = (r - d)/d; p.x += dx*k; p.z += dz*k }
            else {
                let pl = abs(p.x - c.minX), pr = abs(c.maxX - p.x), pt = abs(p.z - c.minZ), pb = abs(c.maxZ - p.z)
                let m = min(min(pl, pr), min(pt, pb))
                if m == pl { p.x = c.minX - r } else if m == pr { p.x = c.maxX + r } else if m == pt { p.z = c.minZ - r } else { p.z = c.maxZ + r }
            }
        }
    }
    p.x = clampF(p.x, -half, half); p.z = clampF(p.z, -half, half)
}
private func rayAABB(_ o: SIMD3<Float>, _ d: SIMD3<Float>, _ mn: SIMD3<Float>, _ mx: SIMD3<Float>, _ maxD: Float) -> Float? {
    var t0: Float = 0, t1 = maxD
    for i in 0..<3 {
        if abs(d[i]) < 1e-6 { if o[i] < mn[i] || o[i] > mx[i] { return nil } }
        else {
            var a = (mn[i] - o[i]) / d[i], b = (mx[i] - o[i]) / d[i]
            if a > b { swap(&a, &b) }; t0 = max(t0, a); t1 = min(t1, b)
            if t0 > t1 { return nil }
        }
    }
    return t0 >= 0 && t0 <= maxD ? t0 : nil
}

// MARK: Procedural PBR Textures
final class TexPack {
    let ground, gunmetal, wood, shadow, flash: UIImage
    init() {
        ground = TexPack.makeGround(); gunmetal = TexPack.makeGunmetal()
        wood = TexPack.makeWood(); shadow = TexPack.makeShadow(); flash = TexPack.makeFlash()
    }
    static func img(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { draw($0.cgContext) }
    }
    static func makeGround() -> UIImage {
        let r = rng32(42)
        return img(256, 256) { g in
            g.setFillColor(UIColor(hex: 0xC9CFD4).cgColor); g.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            for _ in 0..<1200 {
                let v = CGFloat(185 + Int(r()*34))/255
                g.setFillColor(UIColor(red: v, green: v+0.01, blue: v+0.02, alpha: 0.16).cgColor)
                g.fill(CGRect(x: CGFloat(r()*256), y: CGFloat(r()*256), width: 2, height: 2))
            }
            g.setStrokeColor(UIColor(red: 0.28, green: 0.34, blue: 0.4, alpha: 0.18).cgColor); g.setLineWidth(1)
            for i in 1..<4 { let p = CGFloat(i*64); g.move(to: .init(x: p, y: 0)); g.addLine(to: .init(x: p, y: 256)); g.move(to: .init(x: 0, y: p)); g.addLine(to: .init(x: 256, y: p)) }
            g.strokePath(); g.setLineWidth(2); g.stroke(CGRect(x: 1, y: 1, width: 254, height: 254))
        }
    }
    static func makeGunmetal() -> UIImage {
        let r = rng32(991)
        return img(64, 64) { g in
            for y in 0..<64 { let s = CGFloat(44 + Int(r()*18))/255; g.setFillColor(UIColor(red: s, green: s+0.01, blue: s+0.02, alpha: 1).cgColor); g.fill(CGRect(x: 0, y: y, width: 64, height: 1)) }
        }
    }
    static func makeWall(_ hex: Int, _ seamA: CGFloat) -> UIImage {
        let r = rng32(UInt32(hex & 0xFFFF))
        return img(256, 256) { g in
            g.setFillColor(UIColor(hex: hex).cgColor); g.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            for _ in 0..<900 {
                g.setFillColor((r() > 0.5 ? UIColor(white: 1, alpha: 0.08) : UIColor(white: 0.08, alpha: 0.1)).cgColor)
                g.fill(CGRect(x: CGFloat(r()*256), y: CGFloat(r()*256), width: 3, height: 3))
            }
            g.setStrokeColor(UIColor(white: 0.2, alpha: seamA).cgColor); g.setLineWidth(2)
            g.move(to: .init(x: 128, y: 0)); g.addLine(to: .init(x: 128, y: 256)); g.move(to: .init(x: 0, y: 128)); g.addLine(to: .init(x: 256, y: 128)); g.strokePath()
        }
    }
    static func makeCont(_ base: Int, _ stripe: Int, _ label: String) -> UIImage {
        img(256, 128) { g in
            g.setFillColor(UIColor(hex: base).cgColor); g.fill(CGRect(x: 0, y: 0, width: 256, height: 128))
            for x in stride(from: 0, to: 256, by: 8) {
                g.setFillColor(UIColor(white: 1, alpha: 0.09).cgColor); g.fill(CGRect(x: x, y: 0, width: 2, height: 128))
                g.setFillColor(UIColor(white: 0, alpha: 0.22).cgColor); g.fill(CGRect(x: x+4, y: 0, width: 3, height: 128))
            }
            g.setFillColor(UIColor(hex: stripe).cgColor); g.fill(CGRect(x: 0, y: 0, width: 256, height: 10)); g.fill(CGRect(x: 0, y: 118, width: 256, height: 10))
            NSString(string: label).draw(at: .init(x: 14, y: 22), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 14, weight: .bold), .foregroundColor: UIColor(white: 0.94, alpha: 0.65)])
        }
    }
    static func makeBarrier(_ base: Int, _ stripe: Int) -> UIImage {
        img(128, 64) { g in
            g.setFillColor(UIColor(hex: base).cgColor); g.fill(CGRect(x: 0, y: 0, width: 128, height: 64))
            g.setFillColor(UIColor(hex: stripe).cgColor); g.fill(CGRect(x: 0, y: 8, width: 128, height: 11))
            g.setFillColor(UIColor(hex: 0x24272A).cgColor)
            for x in stride(from: -16, to: 144, by: 16) { g.move(to: .init(x: x, y: 19)); g.addLine(to: .init(x: x+7, y: 8)); g.addLine(to: .init(x: x+13, y: 8)); g.addLine(to: .init(x: x+6, y: 19)); g.closePath(); g.fillPath() }
        }
    }
    static func makeWood() -> UIImage {
        img(128, 128) { g in
            g.setFillColor(UIColor(hex: 0x9C7D56).cgColor); g.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            g.setStrokeColor(UIColor(hex: 0x6F5536).cgColor); g.setLineWidth(10); g.stroke(CGRect(x: 5, y: 5, width: 118, height: 118))
            g.move(to: .init(x: 9, y: 119)); g.addLine(to: .init(x: 119, y: 9)); g.strokePath()
        }
    }
    static func makeShadow() -> UIImage {
        img(64, 64) { g in
            let cols = [UIColor(red: 0.07, green: 0.09, blue: 0.12, alpha: 0.5).cgColor, UIColor(red: 0.07, green: 0.09, blue: 0.12, alpha: 0).cgColor] as CFArray
            if let gr = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 1]) {
                g.drawRadialGradient(gr, startCenter: .init(x: 32, y: 32), startRadius: 4, endCenter: .init(x: 32, y: 32), endRadius: 32, options: [])
            }
        }
    }
    static func makeFlash() -> UIImage {
        img(128, 128) { g in
            let cols = [UIColor(red: 1, green: 0.99, blue: 0.85, alpha: 1).cgColor, UIColor(red: 1, green: 0.72, blue: 0.25, alpha: 0.85).cgColor, UIColor(red: 1, green: 0.35, blue: 0, alpha: 0).cgColor] as CFArray
            if let gr = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.35, 1]) {
                g.drawRadialGradient(gr, startCenter: .init(x: 64, y: 64), startRadius: 2, endCenter: .init(x: 64, y: 64), endRadius: 60, options: [])
            }
        }
    }
    static func makeHp(_ hp: Int, _ maxHp: Int, _ trail: Float) -> UIImage {
        img(256, 56) { g in
            let p = NSMutableParagraphStyle(); p.alignment = .center
            NSString(string: "\(max(0, hp)) / \(maxHp)").draw(in: CGRect(x: 0, y: 1, width: 256, height: 26), withAttributes: [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .bold),
                .foregroundColor: UIColor.white, .strokeColor: UIColor.black, .strokeWidth: -3, .paragraphStyle: p
            ])
            g.setFillColor(UIColor(red: 0.05, green: 0.07, blue: 0.09, alpha: 0.85).cgColor); g.fill(CGRect(x: 16, y: 26, width: 224, height: 22))
            let r = clampF(Float(hp)/Float(max(1, maxHp)), 0, 1)
            if trail > r { g.setFillColor(UIColor(red: 1, green: 0.88, blue: 0.55, alpha: 0.9).cgColor); g.fill(CGRect(x: 18, y: 28, width: 220*CGFloat(trail), height: 18)) }
            g.setFillColor(UIColor(hex: r > 0.55 ? 0x22C55E : (r > 0.25 ? 0xF59E0B : 0xEF4444)).cgColor); g.fill(CGRect(x: 18, y: 28, width: 220*CGFloat(r), height: 18))
        }
    }
}

// MARK: GLB & OBJ Real Asset Loaders
struct SoldierTpl { let geo: SCNGeometry; let tex: UIImage?; let minY, h, sf, cx, cz: Float }
enum GLBLoader {
    static func load() -> SoldierTpl? {
        guard let url = Bundle.main.url(forResource: "soldier", withExtension: "glb") ?? Bundle.main.url(forResource: "soldier", withExtension: "glb", subdirectory: "Resources"),
              let data = try? Data(contentsOf: url), data.count > 28, u32(data, 0) == 0x46546C67 else { return nil }
        let jl = Int(u32(data, 12)); guard 20 + jl + 8 <= data.count else { return nil }
        guard let root = (try? JSONSerialization.jsonObject(with: data.subdata(in: 20..<(20+jl)))) as? [String: Any],
              let accs = root["accessors"] as? [[String: Any]], let bvs = root["bufferViews"] as? [[String: Any]],
              let prim = ((root["meshes"] as? [[String: Any]])?.first?["primitives"] as? [[String: Any]])?.first,
              let attrs = prim["attributes"] as? [String: Int], let pI = attrs["POSITION"], let iI = prim["indices"] as? Int else { return nil }
        let binS = 28 + jl
        func sl(_ k: Int) -> (o: Int, c: Int, t: Int, s: Int)? {
            guard k < accs.count, let bi = accs[k]["bufferView"] as? Int, bi < bvs.count else { return nil }
            let bv = bvs[bi]
            return (binS + (bv["byteOffset"] as? Int ?? 0) + (accs[k]["byteOffset"] as? Int ?? 0), accs[k]["count"] as? Int ?? 0, accs[k]["componentType"] as? Int ?? 0, bv["byteStride"] as? Int ?? 0)
        }
        guard let pS = sl(pI), pS.c > 0 else { return nil }
        let ps = pS.s > 0 ? pS.s : 12
        var pD = Data(count: pS.c * 12), mnX: Float = 1e9, mxX: Float = -1e9, mnY: Float = 1e9, mxY: Float = -1e9, mnZ: Float = 1e9, mxZ: Float = -1e9
        pD.withUnsafeMutableBytes { ptr in
            let o = ptr.bindMemory(to: Float.self)
            for i in 0..<pS.c {
                let k = pS.o + i*ps, x = f32(data, k), y = f32(data, k+4), z = f32(data, k+8)
                o[i*3] = x; o[i*3+1] = y; o[i*3+2] = z
                mnX = min(mnX, x); mxX = max(mxX, x); mnY = min(mnY, y); mxY = max(mxY, y); mnZ = min(mnZ, z); mxZ = max(mxZ, z)
            }
        }
        var srcs = [SCNGeometrySource(data: pD, semantic: .vertex, vectorCount: pS.c, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)]
        if let nI = attrs["NORMAL"], let nS = sl(nI), nS.c == pS.c {
            let ns = nS.s > 0 ? nS.s : 12; var nD = Data(count: nS.c * 12)
            nD.withUnsafeMutableBytes { ptr in
                let o = ptr.bindMemory(to: Float.self)
                for i in 0..<nS.c { let k = nS.o + i*ns; o[i*3] = f32(data, k); o[i*3+1] = f32(data, k+4); o[i*3+2] = f32(data, k+8) }
            }
            srcs.append(SCNGeometrySource(data: nD, semantic: .normal, vectorCount: nS.c, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12))
        }
        if let uI = attrs["TEXCOORD_0"], let uS = sl(uI), uS.c == pS.c {
            let us = uS.s > 0 ? uS.s : 8; var uD = Data(count: uS.c * 8)
            uD.withUnsafeMutableBytes { ptr in
                let o = ptr.bindMemory(to: Float.self)
                for i in 0..<uS.c { let k = uS.o + i*us; o[i*2] = f32(data, k); o[i*2+1] = 1.0 - f32(data, k+4) }
            }
            srcs.append(SCNGeometrySource(data: uD, semantic: .texcoord, vectorCount: uS.c, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8))
        }
        guard let iS = sl(iI), iS.c >= 3 else { return nil }
        let bpi = iS.t == 5125 ? 4 : (iS.t == 5123 ? 2 : 0); guard bpi > 0 else { return nil }
        let el = SCNGeometryElement(data: data.subdata(in: iS.o..<(iS.o + iS.c*bpi)), primitiveType: .triangles, primitiveCount: iS.c/3, bytesPerIndex: bpi)
        var img: UIImage?
        if let bi = (root["images"] as? [[String: Any]])?.first?["bufferView"] as? Int, bi < bvs.count {
            let off = binS + (bvs[bi]["byteOffset"] as? Int ?? 0), len = bvs[bi]["byteLength"] as? Int ?? 0
            if off + len <= data.count { img = UIImage(data: data.subdata(in: off..<(off+len))) }
        }
        let maxH = max(mxY - mnY, 0.001), sf: Float = 1.8 / maxH
        return SoldierTpl(geo: SCNGeometry(sources: srcs, elements: [el]), tex: img, minY: mnY, h: maxH, sf: sf, cx: (mnX+mxX)*0.5*sf, cz: (mnZ+mxZ)*0.5*sf)
    }

    static func metalShader(minY: Float, H: Float) -> String {
        let f = { (v: Float) in String(format: "%.6f", v) }
        let sY = f(minY + 0.797*H), sX = f(0.126*H), sZ = f(-0.051*H), eD = f(0.195*H)
        let hY = f(minY + 0.505*H), hX = f(0.072*H), hZ = f(-0.012*H), kY = f(minY + 0.275*H), kZ = f(-0.022*H)
        let spY = f(minY + 0.56*H), nkY = f(minY + 0.875*H), mY = f(minY), Hs = f(H), eX = f(0.315*H)
        return """
        #pragma arguments
        float uTime; float uPhase; float uWalkAmt; float uAim; float uTPose; float uFlinch; float uHeadFlinch;
        #pragma body
        float3 p = _geometry.position.xyz, n = _geometry.normal.xyz;
        float ax = abs(p.x), rY = (p.y - \(mY)) / \(Hs);
        float wLA=0,wRA=0,wLE=0,wRE=0,wLL=0,wRL=0,wLK=0,wRK=0;
        if (ax > 0.114*\(Hs) && rY > 0.67 && rY < 0.92) {
            float w = smoothstep(0.114*\(Hs), 0.172*\(Hs), ax) * smoothstep(0.67, 0.725, rY) * (1.0 - smoothstep(0.865, 0.92, rY));
            float e = smoothstep(\(eX)-0.03*\(Hs), \(eX)+0.04*\(Hs), ax);
            if (p.x >= 0) { wLA = w; wLE = e; } else { wRA = w; wRE = e; }
        }
        if (rY < 0.54) {
            float lb = 1.0 - smoothstep(0.45, 0.54, rY), sb = smoothstep(-0.015*\(Hs), 0.015*\(Hs), p.x), sh = 1.0 - smoothstep(0.24, 0.31, rY);
            wLL = lb*sb; wRL = lb*(1.0-sb); wLK = sh; wRK = sh;
        }
        float wSp = smoothstep(0.51, 0.68, rY), wHd = smoothstep(0.855, 0.90, rY)*(1.0-max(wLA,wRA));
        float act = 1.0-uTPose, wk = uWalkAmt*act, sP = sin(uPhase), cP = cos(uPhase), br = sin(uTime*1.85)*act, am = uAim*act;
        float bob = ((abs(sP)-0.5)*0.022*wk + br*0.008)*(1.0-am*0.55);
        float dR = mix(1.48,1.46,am)*act, eR = mix(-1.68,-1.80,am)*act, pR = (mix(-0.06,-0.24,am)+bob-uFlinch*0.12)*act, yR = mix(0.38,0.50,am)*act;
        float dL = 1.46*act, eL = mix(-0.24,-0.22,am)*act, pL = (mix(-0.66,-1.16,am)+bob-uFlinch*0.12)*act, yL = mix(-0.72,-0.60,am)*act;
        float lsL = -sP*0.28*wk, lsR = sP*0.28*wk, pLf = max(0.0, cP*0.75+sP*0.25), pRf = max(0.0, -cP*0.75-sP*0.25);
        float kbL = pLf*pLf*0.42*wk+0.03*act, kbR = pRf*pRf*0.42*wk+0.03*act;
        if (wLA > 0.001) {
            float3 sp = float3(\(sX),\(sY),\(sZ)), v = p-sp; float c1=cos(-dL),s1=sin(-dL);
            float3 ap = sp+float3(v.x*c1-v.y*s1,v.x*s1+v.y*c1,v.z), an = float3(n.x*c1-n.y*s1,n.x*s1+n.y*c1,n.z);
            if (wLE > 0.001) { float3 ep = float3(\(sX)+cos(dL)*\(eD),\(sY)-sin(dL)*\(eD),\(sZ)), ev=ap-ep; float c2=cos(eL*wLE),s2=sin(eL*wLE); ap=ep+float3(ev.x,ev.y*c2-ev.z*s2,ev.y*s2+ev.z*c2); an=float3(an.x,an.y*c2-an.z*s2,an.y*s2+an.z*c2); }
            float3 sv=ap-sp; float cp=cos(pL),sx=sin(pL),cy=cos(yL),sy=sin(yL);
            float3 rv=float3(sv.x,sv.y*cp-sv.z*sx,sv.y*sx+sv.z*cp), rn=float3(an.x,an.y*cp-an.z*sx,an.y*sx+an.z*cp);
            p=mix(p,sp+float3(rv.x*cy+rv.z*sy,rv.y,-rv.x*sy+rv.z*cy),wLA); n=normalize(mix(n,float3(rn.x*cy+rn.z*sy,rn.y,-rn.x*sy+rn.z*cy),wLA));
        }
        if (wRA > 0.001) {
            float3 sp = float3(-\(sX),\(sY),\(sZ)), v = p-sp; float c1=cos(dR),s1=sin(dR);
            float3 ap = sp+float3(v.x*c1-v.y*s1,v.x*s1+v.y*c1,v.z), an = float3(n.x*c1-n.y*s1,n.x*s1+n.y*c1,n.z);
            if (wRE > 0.001) { float3 ep = float3(-\(sX)-cos(dR)*\(eD),\(sY)-sin(dR)*\(eD),\(sZ)), ev=ap-ep; float c2=cos(eR*wRE),s2=sin(eR*wRE); ap=ep+float3(ev.x,ev.y*c2-ev.z*s2,ev.y*s2+ev.z*c2); an=float3(an.x,an.y*c2-an.z*s2,an.y*s2+an.z*c2); }
            float3 sv=ap-sp; float cp=cos(pR),sx=sin(pR),cy=cos(yR),sy=sin(yR);
            float3 rv=float3(sv.x,sv.y*cp-sv.z*sx,sv.y*sx+sv.z*cp), rn=float3(an.x,an.y*cp-an.z*sx,an.y*sx+an.z*cp);
            p=mix(p,sp+float3(rv.x*cy+rv.z*sy,rv.y,-rv.x*sy+rv.z*cy),wRA); n=normalize(mix(n,float3(rn.x*cy+rn.z*sy,rn.y,-rn.x*sy+rn.z*cy),wRA));
        }
        if (wLL > 0.001) {
            float3 hp=float3(\(hX),\(hY),\(hZ)), kp=float3(\(hX),\(kY),\(kZ)), lp=p, ln=n;
            if (wLK > 0.001) { float c1=cos(kbL*wLK),s1=sin(kbL*wLK); float3 kv=lp-kp; lp=kp+float3(kv.x,kv.y*c1-kv.z*s1,kv.y*s1+kv.z*c1); ln=float3(ln.x,ln.y*c1-ln.z*s1,ln.y*s1+ln.z*c1); }
            float c2=cos(lsL),s2=sin(lsL); float3 hv=lp-hp; lp=hp+float3(hv.x,hv.y*c2-hv.z*s2,hv.y*s2+hv.z*c2); ln=float3(ln.x,ln.y*c2-ln.z*s2,ln.y*s2+ln.z*c2);
            p=mix(p,lp,wLL); n=normalize(mix(n,ln,wLL));
        }
        if (wRL > 0.001) {
            float3 hp=float3(-\(hX),\(hY),\(hZ)), kp=float3(-\(hX),\(kY),\(kZ)), lp=p, ln=n;
            if (wRK > 0.001) { float c1=cos(kbR*wRK),s1=sin(kbR*wRK); float3 kv=lp-kp; lp=kp+float3(kv.x,kv.y*c1-kv.z*s1,kv.y*s1+kv.z*c1); ln=float3(ln.x,ln.y*c1-ln.z*s1,ln.y*s1+ln.z*c1); }
            float c2=cos(lsR),s2=sin(lsR); float3 hv=lp-hp; lp=hp+float3(hv.x,hv.y*c2-hv.z*s2,hv.y*s2+hv.z*c2); ln=float3(ln.x,ln.y*c2-ln.z*s2,ln.y*s2+ln.z*c2);
            p=mix(p,lp,wRL); n=normalize(mix(n,ln,wRL));
        }
        if (wHd > 0.001) {
            float3 np=float3(0,\(nkY),0), hv=p-np; float hP=(-uHeadFlinch*0.38-br*0.006)*wHd, hY=(sin(uTime*0.55)*0.08*(1.0-uWalkAmt)*act+sP*0.022*wk)*wHd;
            float cp=cos(hP),sx=sin(hP),cy=cos(hY),sy=sin(hY); float3 rv=float3(hv.x,hv.y*cp-hv.z*sx,hv.y*sx+hv.z*cp);
            p=np+float3(rv.x*cy+rv.z*sy,rv.y,-rv.x*sy+rv.z*cy);
        }
        if (wSp > 0.001) {
            float3 sp=float3(0,\(spY),0), sv=p-sp; float lx=(0.035*wk+br*0.006-uFlinch*0.20)*wSp, ty=-sP*0.03*wk*wSp;
            float cp=cos(lx),sx=sin(lx),cy=cos(ty),sy=sin(ty); float3 rv=float3(sv.x,sv.y*cp-sv.z*sx,sv.y*sx+sv.z*cp);
            p=sp+float3(rv.x*cy+rv.z*sy,rv.y,-rv.x*sy+rv.z*cy);
        }
        p.y += -abs(sP)*0.009*\(Hs)*wk + br*0.0012*\(Hs);
        _geometry.position = float4(p, 1.0);
        _geometry.normal = normalize(n);
        """
    }
}

struct HandsRaw { let lV, lN, rV, rN: [SIMD3<Float>]; let lW, lS, rW, rS: SIMD3<Float> }
enum HandsLoader {
    static func load() -> HandsRaw? {
        guard let url = Bundle.main.url(forResource: "hands", withExtension: "obj") ?? Bundle.main.url(forResource: "hands", withExtension: "obj", subdirectory: "Resources"),
              let txt = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var vs: [SIMD3<Float>] = [], ns: [SIMD3<Float>] = [], lV: [SIMD3<Float>] = [], lN: [SIMD3<Float>] = [], rV: [SIMD3<Float>] = [], rN: [SIMD3<Float>] = []
        var lw = SIMD3<Float>(0,0,0), ls = lw, rw = lw, rs = lw, clw = 0, cls = 0, crw = 0, crs = 0
        txt.enumerateLines { line, _ in
            if line.hasPrefix("v ") { let p = line.split(separator: " "); if p.count >= 4, let x = Float(p[1]), let y = Float(p[2]), let z = Float(p[3]) { vs.append(.init(x,y,z)) } }
            else if line.hasPrefix("vn ") { let p = line.split(separator: " "); if p.count >= 4, let x = Float(p[1]), let y = Float(p[2]), let z = Float(p[3]) { ns.append(.init(x,y,z)) } }
            else if line.hasPrefix("f ") {
                let toks = line.split(separator: " ").dropFirst()
                var fv: [Int] = [], fn: [Int] = []
                for t in toks {
                    let ps = t.split(separator: "/", omittingEmptySubsequences: false)
                    guard let vi = Int(ps[0]) else { return }
                    fv.append(vi > 0 ? vi-1 : vs.count+vi)
                    fn.append(ps.count >= 3 ? (Int(ps[2]).map { $0 > 0 ? $0-1 : ns.count+$0 } ?? -1) : -1)
                }
                guard fv.count >= 3 else { return }
                for k in 1..<(fv.count-1) {
                    let tri = [(fv[0], fn[0]), (fv[k], fn[k]), (fv[k+1], fn[k+1])]
                    guard tri[0].0 < vs.count, tri[1].0 < vs.count, tri[2].0 < vs.count else { continue }
                    let isR = (vs[tri[0].0].x + vs[tri[1].0].x + vs[tri[2].0].x)/3 >= 0
                    for (vi, ni) in tri {
                        let p = vs[vi], n = (ni >= 0 && ni < ns.count) ? ns[ni] : SIMD3<Float>(0,1,0)
                        if isR { rV.append(p); rN.append(n); if p.y >= 1.21 && p.y <= 1.29 { rw += p; crw += 1 } else if p.y >= 1.48 { rs += p; crs += 1 } }
                        else { lV.append(p); lN.append(n); if p.y >= 1.21 && p.y <= 1.29 { lw += p; clw += 1 } else if p.y >= 1.48 { ls += p; cls += 1 } }
                    }
                }
            }
        }
        guard clw > 0, cls > 0, crw > 0, crs > 0 else { return nil }
        return HandsRaw(lV: lV, lN: lN, rV: rV, rN: rN, lW: lw/Float(clw), lS: ls/Float(cls), rW: rw/Float(crw), rS: rs/Float(crs))
    }
    static func node(_ v: [SIMD3<Float>], _ n: [SIMD3<Float>], _ w: SIMD3<Float>, _ s: SIMD3<Float>, _ dst: SIMD3<Float>, _ twist: Float, _ ch: CharacterId) -> SCNNode {
        let c = v.count; var pA = [Float](repeating: 0, count: c*3), nA = pA, cA = pA, idx = [UInt32](repeating: 0, count: c)
        func rgb(_ h: Int) -> SIMD3<Float> { .init(Float((h>>16)&0xFF)/255, Float((h>>8)&0xFF)/255, Float(h&0xFF)/255) }
        let cSl = rgb(ch.sleeve), cCu = rgb(ch.cuff), cSk = rgb(ch.skin), cGl = rgb(ch.glove)
        for i in 0..<c {
            let vp = v[i], np = n[i]; pA[i*3] = (vp.x-w.x)*0.92; pA[i*3+1] = (vp.y-w.y)*0.92; pA[i*3+2] = (vp.z-w.z)*0.92
            nA[i*3] = np.x; nA[i*3+1] = np.y; nA[i*3+2] = np.z
            let col = vp.y >= 1.40 ? cSl : (vp.y >= 1.375 ? cCu : (vp.y >= 1.29 ? cSk : cGl))
            cA[i*3] = col.x; cA[i*3+1] = col.y; cA[i*3+2] = col.z; idx[i] = UInt32(i)
        }
        let g = SCNGeometry(sources: [
            SCNGeometrySource(data: pA.withUnsafeBytes { Data($0) }, semantic: .vertex, vectorCount: c, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12),
            SCNGeometrySource(data: nA.withUnsafeBytes { Data($0) }, semantic: .normal, vectorCount: c, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12),
            SCNGeometrySource(data: cA.withUnsafeBytes { Data($0) }, semantic: .color, vectorCount: c, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        ], elements: [SCNGeometryElement(data: idx.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: c/3, bytesPerIndex: 4)])
        let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = UIColor.white; m.roughness.contents = 0.74; m.metalness.contents = 0.06; m.isDoubleSided = true
        g.materials = [m]
        let holder = SCNNode(); let dN = simd_normalize(dst)
        holder.simdOrientation = simd_mul(simd_quatf(angle: twist, axis: dN), uQuat(s - w, dN))
        holder.addChildNode(SCNNode(geometry: g)); return holder
    }
}

// MARK: Audio
final class SoundFx {
    private let eng = AVAudioEngine(); private var ps: [AVAudioPlayerNode] = []; private var k = 0; private let sr: Double = 22050
    var enabled = true
    private var bR, bP, bS, bB, bH, bHd, bK, bHu, bD, bKn, bRe: AVAudioPCMBuffer?
    init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        let f = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        for _ in 0..<8 { let p = AVAudioPlayerNode(); eng.attach(p); eng.connect(p, to: eng.mainMixerNode, format: f); ps.append(p) }
        bR = shot(0.18, 180, 0.45, 18); bP = shot(0.10, 210, 0.25, 26); bS = shot(0.36, 95, 0.65, 9); bB = shot(0.15, 165, 0.35, 20)
        bH = beep(0.05, 1400, 880, 0.28); bHd = beep(0.12, 2100, 1200, 0.36); bK = beep(0.22, 880, 1560, 0.32)
        bHu = shot(0.16, 120, 0.28, 16); bD = beep(0.45, 260, 65, 0.38); bKn = shot(0.11, 420, 0.2, 28); bRe = beep(0.09, 520, 310, 0.22)
        try? eng.start()
    }
    private func shot(_ dur: Double, _ freq: Double, _ nA: Float, _ dec: Double) -> AVAudioPCMBuffer? {
        let f = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!, n = Int(sr*dur)
        guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)), let ch = b.floatChannelData?[0] else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { let t = Double(i)/sr; ch[i] = clampF((Float.random(in: -1...1)*nA + sin(Float(2 * .pi * freq * exp(-t*14) * t))*0.35)*Float(exp(-t*dec)), -0.95, 0.95) }
        return b
    }
    private func beep(_ dur: Double, _ f0: Double, _ f1: Double, _ amp: Float) -> AVAudioPCMBuffer? {
        let f = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!, n = Int(sr*dur)
        guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)), let ch = b.floatChannelData?[0] else { return nil }
        b.frameLength = AVAudioFrameCount(n); var ph = 0.0
        for i in 0..<n { let u = Double(i)/Double(n); ph += 2 * .pi * (f0 + (f1 - f0)*u)/sr; ch[i] = sin(Float(ph))*Float(1-u)*amp }
        return b
    }
    private func play(_ b: AVAudioPCMBuffer?, _ v: Float = 0.8) {
        guard enabled, let b = b, !ps.isEmpty else { return }
        if !eng.isRunning { try? eng.start() }
        let p = ps[k % ps.count]; k += 1; p.stop(); p.volume = clampF(v, 0.05, 1); p.scheduleBuffer(b, at: nil, options: [], completionHandler: nil); p.play()
    }
    func gun(_ w: WeaponId) { play(w == .rifle ? bR : (w == .pistol ? bP : (w == .shotgun ? bS : bKn)), w == .shotgun ? 0.92 : 0.7) }
    func bot(_ d: Float) { play(bB, clampF(0.68 - d*0.018, 0.14, 0.62)) }
    func hit(_ h: Bool) { play(h ? bHd : bH, h ? 0.85 : 0.65) }
    func kill() { play(bK, 0.8) }; func hurt() { play(bHu, 0.85) }; func death() { play(bD, 0.85) }; func reload() { play(bRe, 0.55) }
    func stop() { eng.stop() }
}

// MARK: 4 Tactical Maps
private func pbrMat(_ hex: Int = 0xFFFFFF, img: UIImage? = nil, r: Float = 0.86, m: Float = 0.04, em: Int? = nil) -> SCNMaterial {
    let mat = SCNMaterial(); mat.lightingModel = .physicallyBased
    if let i = img { mat.diffuse.contents = i; mat.diffuse.wrapS = .repeat; mat.diffuse.wrapT = .repeat } else { mat.diffuse.contents = UIColor(hex: hex) }
    mat.roughness.contents = r; mat.metalness.contents = m
    if let e = em { mat.emission.contents = UIColor(hex: e) }
    return mat
}
private func addBoxNode(_ p: SCNNode, _ w: Float, _ h: Float, _ d: Float, _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float, rx: Float = 0) {
    let g = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0); g.materials = [m]
    let n = SCNNode(geometry: g); n.position = SCNVector3(x, y, z); n.eulerAngles.x = rx; p.addChildNode(n)
}
private func addCylNode(_ p: SCNNode, _ rad: Float, _ h: Float, _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float, rx: Float = 0) {
    let g = SCNCylinder(radius: CGFloat(rad), height: CGFloat(h)); g.radialSegmentCount = 12; g.materials = [m]
    let n = SCNNode(geometry: g); n.position = SCNVector3(x, y, z); n.eulerAngles.x = rx; p.addChildNode(n)
}

enum MapBuilder {
    static func build(_ id: MapId, _ tex: TexPack) -> MapData {
        let root = SCNNode(); var cols: [Collider] = []
        let cap = pbrMat(0x6F767B, r: 0.88), steel = pbrMat(0x30363C, r: 0.48, m: 0.72), wood = pbrMat(img: tex.wood, r: 0.84)
        func box(_ cx: Float, _ cz: Float, _ w: Float, _ h: Float, _ d: Float, _ m: SCNMaterial, by: Float = 0, c: Bool = true, k: Bool = false) {
            let g = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0); g.materials = [m]
            let n = SCNNode(geometry: g); n.position = SCNVector3(cx, by + h*0.5, cz); n.castsShadow = true; root.addChildNode(n)
            if k { addBoxNode(root, w+0.14, 0.16, d+0.14, cap, cx, by+h+0.08, cz) }
            if c { cols.append(Collider(minX: cx-w*0.5, maxX: cx+w*0.5, minZ: cz-d*0.5, maxZ: cz+d*0.5, maxY: by+h)) }
        }
        func bar(_ cx: Float, _ cz: Float, _ len: Float, _ bm: SCNMaterial) {
            box(cx, cz, len, 1.05, 0.68, bm); box(cx, cz, len-0.08, 0.28, 0.34, cap, by: 1.04, c: false)
        }
        func perim(_ half: Float, _ h: Float, _ wm: SCNMaterial) {
            box(0, -half, half*2+0.7, h, 0.7, wm, k: true); box(0, half, half*2+0.7, h, 0.7, wm, k: true)
            box(-half, 0, 0.7, h, half*2, wm, k: true); box(half, 0, 0.7, h, half*2, wm, k: true)
        }
        func pole(_ x: Float, _ z: Float, _ lit: Bool) {
            addCylNode(root, 0.1, 7.4, steel, x, 3.7, z)
            if lit { let l = SCNLight(); l.type = .omni; l.color = UIColor(hex: 0xFFD79E); l.intensity = 1350; l.attenuationEndDistance = 30; let n = SCNNode(); n.light = l; n.position = SCNVector3(x, 6.8, z); root.addChildNode(n) }
            cols.append(Collider(minX: x-0.35, maxX: x+0.35, minZ: z-0.35, maxZ: z+0.35, maxY: 7.5))
        }
        switch id {
        case .shoothouse:
            let w = pbrMat(img: TexPack.makeWall(0x9AA0A4, 0.36)), o = pbrMat(img: TexPack.makeCont(0x4E5C45, 0x343F2D, "SEC-04"), r: 0.62, m: 0.38)
            let s = pbrMat(img: TexPack.makeCont(0x415668, 0x2A3946, "YARD-2"), r: 0.64, m: 0.36), ru = pbrMat(img: TexPack.makeCont(0x7C4338, 0x4F2821, "OPS-09"), r: 0.68, m: 0.34)
            let bm = pbrMat(img: TexPack.makeBarrier(0xB4B1A6, 0xD49A2A))
            perim(22, 3.8, w)
            box(-10.5, 4.8, 2.5, 2.6, 6.2, o); box(-13.8, -3.5, 2.5, 2.6, 6.2, s); box(-13.8, -3.5, 2.5, 2.4, 6.2, ru, by: 2.6, c: false); box(-9.5, -13.2, 6.2, 2.6, 2.5, o)
            bar(-3.6, 6.6, 3.0, bm); bar(3.6, 6.6, 3.0, bm); bar(0, -8.8, 3.4, bm)
            box(-4.8, -0.6, 1.35, 1.35, 1.35, wood); box(-4.8, -0.6, 1, 1, 1, wood, by: 1.35, c: false); box(-5.6, 0.9, 1.05, 1.05, 1.05, wood)
            box(4.8, -4.8, 1.35, 1.35, 1.35, wood); box(5.6, -3.4, 1.05, 1.05, 1.05, wood)
            box(8.4, 2.2, 2.8, 2.9, 0.48, w, k: true); box(14.6, 2.2, 3.6, 2.9, 0.48, w, k: true); box(7.2, -1.8, 0.48, 2.9, 3.6, w, k: true); box(7.2, -8.0, 0.48, 2.9, 3.4, w, k: true); box(11.8, -9.8, 9.2, 2.9, 0.48, w, k: true)
            box(12.2, -3.8, 1.4, 1.25, 1.4, wood); box(10.6, -6.5, 1.15, 1.15, 1.15, wood)
            box(0, -17.6, 8.8, 3.2, 3.8, w, k: true); box(0, -17.6, 6.4, 2.2, 2.8, cap, by: 3.2, c: false); box(11.5, 15.2, 5.4, 2.6, 2.4, ru); bar(-11.5, 14.5, 3.6, bm)
            pole(-19.5, -19.5, false); pole(19.5, -19.5, false); pole(-19.5, 19.5, false); pole(19.5, 19.5, false)
            return MapData(id: id, root: root, theme: .init(sky: 0xD5DDE4, hemi: 680, keyCol: 0xFFF1DC, keyInt: 1650, keyPos: .init(16,22,14), rimCol: 0xA8C8EA, rimInt: 520, ground: 0xDADFE3, night: false), cols: cols,
                           wps: [(0,1.5),(2.6,-2),(2.2,-5.6),(-2.4,-5.6),(-2.6,-2),(-1.4,2.8),(2,3.2),(0,-1.2)],
                           spawns: [(0,11.2,0),(-16.5,13.5,-0.68),(16.8,9.8,0.72),(17.5,-14.2,2.35),(-17.2,-14.5,-2.4),(0,-12.6,.pi)], half: 21.1)
        case .desert:
            let w = pbrMat(img: TexPack.makeWall(0xC9B086, 0.35)), t = pbrMat(img: TexPack.makeCont(0xA68B60, 0x6F5B3C, "DST-01"), r: 0.72, m: 0.25)
            let ru = pbrMat(img: TexPack.makeCont(0x8B4F39, 0x573123, "OUT-07"), r: 0.72, m: 0.28), bm = pbrMat(img: TexPack.makeBarrier(0xC9B38B, 0xC86F2A)), cl = pbrMat(0xB05336, r: 0.95)
            perim(24, 4.0, w); box(0, 0, 5.2, 1.35, 5.2, w, k: true); box(0, 0, 2.2, 2.3, 2.2, cap, by: 1.35, c: false); box(0, 0, 5.8, 0.14, 5.8, cl, by: 3.75, c: false)
            box(-11.5, 6.8, 5.4, 2.8, 0.7, w, k: true); box(-14, 9.2, 0.7, 2.8, 5.2, w, k: true); box(11.5, 6.8, 5.4, 2.8, 0.7, w, k: true); box(14, 9.2, 0.7, 2.8, 5.2, w, k: true)
            box(-11.2, -8.5, 2.6, 2.6, 6.2, t); box(11.2, -8.5, 2.6, 2.6, 6.2, ru)
            bar(-5.8, 10.5, 3.4, bm); bar(5.8, 10.5, 3.4, bm); bar(-6.2, -10.5, 3.4, bm); bar(6.2, -10.5, 3.4, bm)
            box(-8.5, -1.2, 1.4, 1.4, 1.4, wood); box(8.5, 1.2, 1.4, 1.4, 1.4, wood); box(0, -18.8, 4.4, 6.4, 4.4, w, k: true)
            return MapData(id: id, root: root, theme: .init(sky: 0xE6D4B5, hemi: 720, keyCol: 0xFFE4B5, keyInt: 1800, keyPos: .init(18,21,10), rimCol: 0x9CC0E0, rimInt: 440, ground: 0xCBB086, night: false), cols: cols,
                           wps: [(-4.8,4.8),(4.8,4.8),(5.2,-4.8),(-5.2,-4.8),(0,-8.5),(0,8.2),(-7.2,1.8),(7.2,-1.8)],
                           spawns: [(0,16.5,0),(-18.5,16.5,-0.78),(18.5,16.5,0.78),(-18.5,-16.5,-2.35),(18.5,-16.5,2.35),(0,-13.5,.pi)], half: 23.1)
        case .warehouse:
            let w = pbrMat(img: TexPack.makeWall(0x6F7982, 0.45), r: 0.85, m: 0.14), bl = pbrMat(img: TexPack.makeCont(0x2D5A7C, 0x1C394F, "CRG-11"), r: 0.58, m: 0.42)
            let am = pbrMat(img: TexPack.makeCont(0xB07228, 0x734817, "DOCK-4"), r: 0.6, m: 0.4), ru = pbrMat(img: TexPack.makeCont(0x7D3733, 0x4D201D, "PORT-8"), r: 0.64, m: 0.38)
            let bm = pbrMat(img: TexPack.makeBarrier(0x8F9AA4, 0xD49A2A))
            perim(23, 4.2, w)
            box(-7.8, 5.2, 2.5, 2.6, 6.2, bl); box(-7.8, 5.2, 2.5, 2.4, 6.2, am, by: 2.6, c: false)
            box(7.8, -5.2, 2.5, 2.6, 6.2, am); box(7.8, -5.2, 2.5, 2.4, 6.2, bl, by: 2.6, c: false)
            box(-7.8, -7.8, 2.5, 2.6, 6.2, ru); box(7.8, 7.8, 2.5, 2.6, 6.2, ru); box(-16.2, 0, 2.5, 2.6, 6.8, bl); box(16.2, 0, 2.5, 2.6, 6.8, bl)
            box(0, 0, 2.1, 1.35, 2.1, wood); box(0, 0, 1.3, 1.1, 1.3, wood, by: 1.35, c: false); box(-2.8, -2.5, 1.25, 1.25, 1.25, wood); box(2.8, 2.5, 1.25, 1.25, 1.25, wood)
            for gz: Float in [-8, 8] { box(-18.5, gz, 0.55, 7.2, 0.55, steel); box(18.5, gz, 0.55, 7.2, 0.55, steel); box(0, gz, 37.6, 0.6, 0.7, steel, by: 6.8, c: false) }
            bar(-3.8, 12.2, 3.0, bm); bar(3.8, -12.2, 3.0, bm)
            return MapData(id: id, root: root, theme: .init(sky: 0xC6D2DC, hemi: 680, keyCol: 0xEEF4FA, keyInt: 1500, keyPos: .init(-16,22,16), rimCol: 0xA4BDD4, rimInt: 500, ground: 0x9AA2A8, night: false), cols: cols,
                           wps: [(-3.5,4.5),(3.5,-4.5),(0,7.2),(0,-7.2),(-4.2,-5.2),(4.2,5.2),(-12.2,0),(12.2,0)],
                           spawns: [(0,16.5,0),(-12.5,16.2,-0.45),(12.5,16.2,0.45),(0,-16.5,.pi),(-12.5,-16.2,-2.6),(12.5,-16.2,2.6)], half: 22.1)
        case .night_compound:
            let w = pbrMat(img: TexPack.makeWall(0x545D68, 0.55), r: 0.88, m: 0.08), dk = pbrMat(img: TexPack.makeCont(0x2D3834, 0x1A221F, "NGT-03"), r: 0.65, m: 0.4)
            let nv = pbrMat(img: TexPack.makeCont(0x283647, 0x18222E, "BLK-06"), r: 0.65, m: 0.4), bm = pbrMat(img: TexPack.makeBarrier(0x4F5862, 0xD99A28))
            perim(22, 3.8, w)
            box(-4.4, 3.8, 1.8, 3.0, 1.8, w, k: true); box(4.4, 3.8, 1.8, 3.0, 1.8, w, k: true); box(-4.4, -4.4, 1.8, 3.0, 1.8, w, k: true); box(4.4, -4.4, 1.8, 3.0, 1.8, w, k: true)
            bar(0, 2.2, 3.2, bm); bar(0, -5.8, 3.2, bm)
            box(-11.8, 0, 2.5, 2.6, 6.4, dk); box(11.8, 0, 2.5, 2.6, 6.4, nv); box(-10.2, -11.5, 5.8, 2.6, 2.5, nv); box(10.2, 11.5, 5.8, 2.6, 2.5, dk)
            box(-7.8, 6.2, 1.3, 1.3, 1.3, wood); box(7.8, -6.2, 1.3, 1.3, 1.3, wood)
            box(0, -0.3, 9.2, 0.25, 0.35, pbrMat(0xFFD28A, r: 0.2, em: 0xFFB347), by: 3.2, c: false)
            pole(-18.5, -18.5, true); pole(18.5, -18.5, false); pole(-18.5, 18.5, false); pole(18.5, 18.5, true)
            let cl = SCNLight(); cl.type = .omni; cl.color = UIColor(hex: 0xFFD292); cl.intensity = 1200; cl.attenuationEndDistance = 28
            let cn = SCNNode(); cn.light = cl; cn.position = .init(0, 4.2, -0.3); root.addChildNode(cn)
            return MapData(id: id, root: root, theme: .init(sky: 0x1D2733, hemi: 420, keyCol: 0xAEC8E8, keyInt: 680, keyPos: .init(14,22,12), rimCol: 0xFFC67D, rimInt: 380, ground: 0x626C76, night: true), cols: cols,
                           wps: [(0,-1.8),(-2.2,0.2),(2.2,0.2),(0,5.2),(0,-8.8),(-7.2,-4.5),(7.2,4.5),(-7.2,1.8)],
                           spawns: [(0,14.2,0),(-15.8,13.8,-0.68),(15.8,-13.8,2.45),(-15.8,-13.8,-2.45),(16.2,5.8,1.25),(0,-14.5,.pi)], half: 21.1)
        }
    }
}

// MARK: Viewmodel (Real hands.obj + 4 Weapons)
final class Viewmodel {
    let root = SCNNode(), pivot = SCNNode(), rArm = SCNNode(), lArm = SCNNode(), muzzle = SCNNode(), flash = SCNNode()
    private var weps: [WeaponId: SCNNode] = [:], rMag: SCNNode?, pMag: SCNNode?, pSlide: SCNNode?, sPump: SCNNode?
    private var id: WeaponId = .rifle, cur = SIMD3<Float>(0.205, -0.215, -0.37)
    private var bob: Float = 0, recZ: Float = 0, recP: Float = 0, flT: Float = 0, swX: Float = 0, swY: Float = 0, rlP: Float = 0, slK: Float = 0, pmP: Float = 0, shP: Float = 0, shC = 0

    init(_ tex: TexPack, _ ch: CharacterId, _ hands: HandsRaw?) {
        root.addChildNode(pivot); pivot.addChildNode(rArm); pivot.addChildNode(lArm)
        if let h = hands {
            let r = HandsLoader.node(h.rV, h.rN, h.rW, h.rS, .init(0.45,-0.35,0.82), 0.4, ch); r.position = .init(0.024,-0.056,0.135); rArm.addChildNode(r)
            let l = HandsLoader.node(h.lV, h.lN, h.lW, h.lS, .init(-0.48,-0.34,0.80), -0.42, ch); l.position = .init(-0.026,-0.036,-0.185); lArm.addChildNode(l)
        } else {
            let sm = pbrMat(ch.sleeve, r: 0.88), gm = pbrMat(ch.glove, r: 0.62)
            addBoxNode(rArm, 0.06, 0.06, 0.28, sm, 0.03, -0.06, 0.22); addBoxNode(rArm, 0.055, 0.055, 0.08, gm, 0.02, -0.05, 0.08)
            addBoxNode(lArm, 0.06, 0.06, 0.28, sm, -0.03, -0.04, -0.06); addBoxNode(lArm, 0.055, 0.055, 0.08, gm, -0.02, -0.03, -0.18)
        }
        let gm = pbrMat(0x3B4046, img: tex.gunmetal, r: 0.34, m: 0.82), dk = pbrMat(0x202428, r: 0.42, m: 0.68), tn = pbrMat(0x7A6C52, r: 0.72), wd = pbrMat(0x5C3C24, r: 0.68), pl = pbrMat(0x191B1E, r: 0.62, m: 0.14), cr = pbrMat(0x9AA2AA, r: 0.22, m: 0.92), rd = pbrMat(0xFF3B30, r: 0.2, em: 0xFF3B30), nd = pbrMat(0x52FF88, r: 0.2, em: 0x52FF88), sh = pbrMat(0x9E2B25, r: 0.48)
        // M4A1
        let rf = SCNNode()
        addBoxNode(rf, 0.056, 0.068, 0.24, gm, 0, 0.04, 0.02); addBoxNode(rf, 0.052, 0.052, 0.19, dk, 0, -0.008, 0.045); addBoxNode(rf, 0.028, 0.012, 0.44, dk, 0, 0.078, -0.08)
        addBoxNode(rf, 0.036, 0.024, 0.078, dk, 0, 0.097, 0.02); addBoxNode(rf, 0.008, 0.056, 0.068, dk, -0.026, 0.135, 0.02); addBoxNode(rf, 0.008, 0.056, 0.068, dk, 0.026, 0.135, 0.02); addBoxNode(rf, 0.06, 0.008, 0.068, dk, 0, 0.161, 0.02); addBoxNode(rf, 0.006, 0.006, 0.004, rd, 0, 0.135, -0.004)
        addBoxNode(rf, 0.052, 0.058, 0.25, tn, 0, 0.04, -0.22); addCylNode(rf, 0.017, 0.095, pl, 0, -0.042, -0.215, rx: 0.06); addCylNode(rf, 0.012, 0.28, gm, 0, 0.042, -0.4, rx: .pi*0.5); addCylNode(rf, 0.015, 0.055, dk, 0, 0.042, -0.545, rx: .pi*0.5)
        let rm = SCNNode(); rm.position = .init(0,-0.02,-0.02); addBoxNode(rm, 0.036, 0.11, 0.068, tn, 0, -0.052, 0.005, rx: 0.16); addBoxNode(rm, 0.036, 0.088, 0.068, pl, 0, -0.128, -0.015, rx: 0.34); rf.addChildNode(rm); rMag = rm
        addBoxNode(rf, 0.034, 0.115, 0.048, pl, 0, -0.062, 0.112, rx: 0.3); addCylNode(rf, 0.019, 0.18, gm, 0, 0.032, 0.22, rx: .pi*0.5); addBoxNode(rf, 0.046, 0.112, 0.12, tn, 0, 0.006, 0.28)
        pivot.addChildNode(rf); weps[.rifle] = rf
        // USP
        let pt = SCNNode(); addBoxNode(pt, 0.034, 0.038, 0.175, pl, 0, 0.014, -0.01); addBoxNode(pt, 0.033, 0.12, 0.052, pl, 0, -0.056, 0.072, rx: 0.24)
        let sl = SCNNode(); addBoxNode(sl, 0.036, 0.04, 0.18, gm, 0, 0.048, -0.005); addBoxNode(sl, 0.004, 0.004, 0.004, nd, -0.01, 0.074, 0.083); addBoxNode(sl, 0.004, 0.004, 0.004, nd, 0.01, 0.074, 0.083); addBoxNode(sl, 0.004, 0.004, 0.004, nd, 0, 0.074, -0.079); pt.addChildNode(sl); pSlide = sl
        addCylNode(pt, 0.0165, 0.165, dk, 0, 0.05, -0.175, rx: .pi*0.5); let pm = SCNNode(); addBoxNode(pm, 0.026, 0.02, 0.044, tn, 0, -0.118, 0.088, rx: 0.24); pt.addChildNode(pm); pMag = pm
        pt.isHidden = true; pivot.addChildNode(pt); weps[.pistol] = pt
        // M870
        let sg = SCNNode(); addBoxNode(sg, 0.054, 0.078, 0.24, gm, 0, 0.036, 0.03); for i in 0..<4 { addCylNode(sg, 0.0095, 0.046, sh, -0.039, 0.042, -0.018 + Float(i)*0.032) }
        addCylNode(sg, 0.017, 0.56, dk, 0, 0.058, -0.35, rx: .pi*0.5); addCylNode(sg, 0.0145, 0.44, gm, 0, 0.022, -0.29, rx: .pi*0.5); addBoxNode(sg, 0.044, 0.088, 0.24, wd, 0, -0.016, 0.23, rx: 0.22)
        let sp = SCNNode(); addBoxNode(sp, 0.058, 0.052, 0.18, wd, 0, 0.012, -0.24); sg.addChildNode(sp); sPump = sp
        sg.isHidden = true; pivot.addChildNode(sg); weps[.shotgun] = sg
        // Knife
        let kn = SCNNode(); let bp = UIBezierPath(); bp.move(to: .init(x: 0, y: -0.016)); bp.addLine(to: .init(x: 0.20, y: -0.015)); bp.addQuadCurve(to: .init(x: 0.285, y: 0.012), controlPoint: .init(x: 0.26, y: -0.008)); bp.addLine(to: .init(x: 0.23, y: 0.022)); bp.addLine(to: .init(x: 0, y: 0.02)); bp.close()
        let bg = SCNShape(path: bp, extrusionDepth: 0.006); bg.chamferRadius = 0.0015; bg.materials = [cr]
        let bn = SCNNode(geometry: bg); bn.position = .init(0, 0.02, -0.03); bn.eulerAngles.y = .pi*0.5; kn.addChildNode(bn)
        addBoxNode(kn, 0.024, 0.064, 0.016, dk, 0, 0.02, -0.028); addCylNode(kn, 0.017, 0.145, tn, 0, 0.014, 0.05, rx: .pi*0.5); kn.eulerAngles = .init(0.18, 0.25, 0.24)
        kn.isHidden = true; pivot.addChildNode(kn); weps[.knife] = kn

        pivot.addChildNode(muzzle)
        let fm = SCNMaterial(); fm.diffuse.contents = tex.flash; fm.blendMode = .add; fm.writesToDepthBuffer = false; fm.isDoubleSided = true
        let fp = SCNPlane(width: 0.26, height: 0.26); fp.materials = [fm]; flash.geometry = fp; flash.constraints = [SCNBillboardConstraint()]; flash.isHidden = true; pivot.addChildNode(flash)
        set(.rifle)
    }
    private func cfg(_ w: WeaponId) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        switch w {
        case .rifle: return (.init(0.205,-0.215,-0.37), .init(0,-0.134,-0.265), .init(0,0.042,-0.585), .init(0,0,0), .init(0,0,0))
        case .pistol: return (.init(0.165,-0.195,-0.33), .init(0,-0.072,-0.29), .init(0,0.05,-0.27), .init(0.002,-0.022,0.255), .init(0,0.008,-0.03))
        case .shotgun: return (.init(0.215,-0.215,-0.36), .init(0,-0.088,-0.285), .init(0,0.058,-0.64), .init(0,0.022,-0.025), .init(0,0.02,0.02))
        case .knife: return (.init(0.21,-0.165,-0.29), .init(0.18,-0.155,-0.27), .init(0,0.02,-0.28), .init(-0.35,-0.32,0.25), .init(0.012,0.055,-0.085))
        }
    }
    func set(_ w: WeaponId) {
        id = w; for (k, n) in weps { n.isHidden = k != w }; let c = cfg(w)
        muzzle.simdPosition = c.2; flash.simdPosition = c.2; lArm.isHidden = w == .knife; lArm.simdPosition = c.3; rArm.simdPosition = c.4; rlP = 0; shP = 0
    }
    func fire() {
        if id == .knife { shP = 0.001; shC = (shC + 1) % 3; return }
        let h: Float = id == .shotgun ? 1.85 : (id == .pistol ? 0.9 : 1.0)
        recZ = min(0.095, recZ + 0.036*h); recP = min(0.19, recP + 0.068*h); flT = id == .shotgun ? 0.075 : 0.05; flash.isHidden = false
        let s: Float = id == .shotgun ? 1.5 : (id == .pistol ? 0.65 : 0.95); flash.scale = .init(s, s, s)
        if id == .pistol { slK = 1 }; if id == .shotgun { pmP = 0.001 }
    }
    func update(_ dt: Float, _ el: Float, _ mr: Float, _ lx: Float, _ ly: Float, _ aim: Bool, _ rel: Bool) {
        let c = cfg(id), t = aim ? c.1 : c.0
        cur.x = dampF(cur.x, t.x, 14, dt); cur.y = dampF(cur.y, t.y, 14, dt); cur.z = dampF(cur.z, t.z, 14, dt)
        let ls: Float = aim ? 0.32 : 1
        swX = dampF(swX, clampF(-lx*0.008*ls, -0.03, 0.03), 10, dt); swY = dampF(swY, clampF(ly*0.008*ls, -0.025, 0.025), 10, dt)
        if mr > 0.05 { bob += dt * 7.8 * mr }
        recZ = dampF(recZ, 0, 16, dt); recP = dampF(recP, 0, 14, dt)
        if flT > 0 { flT -= dt; if flT <= 0 { flash.isHidden = true } }
        if slK > 0 { slK = max(0, slK - dt*11); pSlide?.position.z = slK*0.048 }
        if pmP > 0 { pmP += dt*2.4; if pmP >= 1 { pmP = 0; sPump?.position.z = 0 } else { sPump?.position.z = sin(pmP * .pi)*0.1 } }
        var rZ: Float = 0, rY: Float = 0
        if rel { rlP = min(1, rlP + dt*0.92); let e = sin(rlP * .pi); rZ = e*0.42; rY = -e*0.055; rMag?.position.y = -0.02 - e*0.17; pMag?.position.y = -e*0.17 }
        else { rlP = 0; rMag?.position.y = -0.02; pMag?.position.y = 0 }
        var sX: Float = 0, sZ: Float = 0, sRY: Float = 0
        if shP > 0 { shP += dt*3.4; if shP >= 1 { shP = 0 } else { let a = sin(shP * .pi); sX = -a*0.26; sZ = -a*0.18; sRY = a*(shC == 0 ? 0.9 : -0.9) } }
        let bs: Float = aim ? 0.25 : 1
        pivot.position = .init(cur.x + swX + cos(bob)*0.01*mr*bs + sX, cur.y + swY - abs(sin(bob))*0.012*mr*bs + sin(el*1.8)*0.003*bs + rY, cur.z + recZ + sZ)
        pivot.eulerAngles = .init(recP - swY, swX*1.3 + sRY, rZ)
    }
}

// MARK: Bot Entity
final class Bot {
    let root = SCNNode(), body = SCNNode(), rifle = SCNNode(), muz = SCNNode(), rFlash = SCNNode(), hpNode = SCNNode()
    let mat: SCNMaterial?
    var pos = SIMD3<Float>(0,0,0), yaw: Float = 0, hp = 100, trail: Float = 100, alive = true
    var rTimer: Float = 0, wp = 0, pTimer: Float = 0, speed: Float = 0, los: Float = 0, aim = false, aBlend: Float = 0
    var walk: Float = 0, ph: Float = Float.random(in: 0...6.28), tp: Float = 0, fl: Float = 0, hfl: Float = 0, hitF: Float = 0, rfT: Float = 0, rec: Float = 0, dP: Float = 0
    var fCD: Float = 0.45, bLeft = 3, bPause: Float = 0.9, lastHp = -1, hpOn = true
    static let fG = SIMD3<Float>(-0.167,1.158,0.215), aG = SIMD3<Float>(-0.129,1.249,0.236)
    static let fQ = simd_mul(simd_quatf(angle: -0.22, axis: simd_normalize(.init(0.145,-0.163,0.085))), uQuat(.init(0,0,1), .init(0.145,-0.163,0.085)))
    static let aQ = simd_mul(simd_quatf(angle: -0.08, axis: simd_normalize(.init(0.069,0.014,0.218))), uQuat(.init(0,0,1), .init(0.069,0.014,0.218)))

    init(_ tpl: SoldierTpl?, _ tex: TexPack, _ mod: String?) {
        root.addChildNode(body)
        if let t = tpl, let g = t.geo.copy() as? SCNGeometry {
            let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = t.tex ?? UIColor(hex: 0x5A6148); m.roughness.contents = 0.8; m.metalness.contents = 0; m.isDoubleSided = true
            if let md = mod { m.shaderModifiers = [.geometry: md]; for k in ["uTime","uPhase","uWalkAmt","uAim","uTPose","uFlinch","uHeadFlinch"] { m.setValue(NSNumber(value: Float(0)), forKey: k) } }
            g.materials = [m]; mat = m
            let n = SCNNode(geometry: g); n.scale = .init(t.sf, t.sf, t.sf); n.position = .init(-t.cx, -t.minY*t.sf, -t.cz); n.castsShadow = true; body.addChildNode(n)
        } else {
            mat = nil
            addBoxNode(body, 0.36, 0.56, 0.24, pbrMat(0x2B3029), 0, 1.18, 0)
            addBoxNode(body, 0.22, 0.24, 0.22, pbrMat(0xC99A78), 0, 1.60, 0)
            addBoxNode(body, 0.26, 0.14, 0.27, pbrMat(0x3D4433), 0, 1.69, -0.01)
            addBoxNode(body, 0.14, 0.88, 0.15, pbrMat(0x545D44), -0.1, 0.44, 0); addBoxNode(body, 0.14, 0.88, 0.15, pbrMat(0x545D44), 0.1, 0.44, 0)
        }
        let gm = pbrMat(0x2A2F35, r: 0.38, m: 0.72), dp = pbrMat(0x1C2023, r: 0.68, m: 0.14), ta = pbrMat(0x5C5342, r: 0.72)
        addBoxNode(rifle, 0.044, 0.068, 0.21, gm, 0, 0.048, 0.03); addBoxNode(rifle, 0.026, 0.014, 0.42, dp, 0, 0.088, 0.125)
        addBoxNode(rifle, 0.028, 0.145, 0.056, ta, 0, -0.048, 0.088, rx: -0.14); addBoxNode(rifle, 0.036, 0.098, 0.115, ta, 0, 0.032, -0.255)
        addBoxNode(rifle, 0.048, 0.056, 0.22, dp, 0, 0.052, 0.245); addBoxNode(rifle, 0.024, 0.024, 0.22, gm, 0, 0.054, 0.455); addBoxNode(rifle, 0.044, 0.046, 0.066, dp, 0, 0.116, 0.045)
        muz.position = .init(0, 0.054, 0.62); rifle.addChildNode(muz)
        let fm = SCNMaterial(); fm.diffuse.contents = tex.flash; fm.blendMode = .add; fm.writesToDepthBuffer = false; fm.isDoubleSided = true
        let fg = SCNPlane(width: 0.32, height: 0.32); fg.materials = [fm]; rFlash.geometry = fg; rFlash.constraints = [SCNBillboardConstraint()]; rFlash.position = muz.position; rFlash.isHidden = true; rifle.addChildNode(rFlash)
        body.addChildNode(rifle)
        let sg = SCNPlane(width: 1.4, height: 1.1); let sm = SCNMaterial(); sm.diffuse.contents = tex.shadow; sm.writesToDepthBuffer = false; sg.materials = [sm]
        let sn = SCNNode(geometry: sg); sn.eulerAngles.x = -.pi*0.5; sn.position = .init(0, 0.015, 0); root.addChildNode(sn)
        let hg = SCNPlane(width: 0.92, height: 0.20); let hm = SCNMaterial(); hm.diffuse.contents = TexPack.makeHp(100, 100, 1); hm.lightingModel = .constant; hm.writesToDepthBuffer = false; hm.isDoubleSided = true; hg.materials = [hm]
        hpNode.geometry = hg; hpNode.position = .init(0, 2.08, 0); hpNode.constraints = [SCNBillboardConstraint()]; root.addChildNode(hpNode)
    }
    func drawHp(_ force: Bool = false) {
        if !force && hp == lastHp && abs(trail - Float(hp)) < 0.5 { return }
        lastHp = hp; hpNode.geometry?.firstMaterial?.diffuse.contents = TexPack.makeHp(hp, 100, trail/100)
    }
    func update(_ dt: Float, _ el: Float, _ pose: BotPose, _ flip: Bool) {
        if trail > Float(hp) { trail = dampF(trail, Float(hp), 4.5, dt); drawHp(true) }
        if rfT > 0 { rfT -= dt; if rfT <= 0 { rFlash.isHidden = true } }
        if rec > 0 { rec = max(0, rec - dt*11) }
        if !alive {
            dP = min(1, dP + dt*2.4); let e = 1 - pow(1-dP, 3); body.eulerAngles.x = -.pi*0.5*e; body.position.y = e*0.14; hpNode.isHidden = true; rFlash.isHidden = true; return
        }
        tp = dampF(tp, pose == .tpose ? 1 : 0, 8, dt)
        aBlend = dampF(aBlend, (aim && pose != .tpose) ? 1 : 0, 7.5, dt)
        walk = dampF(walk, (pose == .patrol && !aim) ? clampF(speed/1.18, 0, 1) : 0, 9, dt)
        if walk > 0.01 { ph += dt*(3.6 + walk*1.45) }
        var fv: Float = 0; if fl > 0 { fl = max(0, fl - dt*5.2); fv = sin(fl * .pi)*fl }
        var hfv: Float = 0; if hfl > 0 { hfl = max(0, hfl - dt*5.8); hfv = sin(hfl * .pi)*hfl }
        if hitF > 0 { hitF = max(0, hitF - dt*7); mat?.emission.contents = UIColor(red: CGFloat(hitF*0.42), green: CGFloat(hitF*0.12), blue: 0.04, alpha: 1) } else { mat?.emission.contents = UIColor.black }
        if let m = mat {
            m.setValue(NSNumber(value: el), forKey: "uTime"); m.setValue(NSNumber(value: ph), forKey: "uPhase"); m.setValue(NSNumber(value: walk), forKey: "uWalkAmt")
            m.setValue(NSNumber(value: aBlend), forKey: "uAim"); m.setValue(NSNumber(value: tp), forKey: "uTPose"); m.setValue(NSNumber(value: fv), forKey: "uFlinch"); m.setValue(NSNumber(value: hfv), forKey: "uHeadFlinch")
        }
        rifle.isHidden = pose == .tpose
        if !rifle.isHidden {
            let w = aBlend*(1-tp), sP = sin(ph), bp = Bot.fG + (Bot.aG - Bot.fG)*w
            rifle.simdPosition = .init(bp.x - sP*0.008*walk, bp.y - abs(sP)*0.014*walk + sin(el*1.85)*0.002, bp.z - fv*0.055 - rec*0.032)
            rifle.simdOrientation = simd_slerp(Bot.fQ, Bot.aQ, w)
        }
        body.eulerAngles.x = 0; body.position.y = 0; root.simdPosition = pos; root.eulerAngles.y = yaw + (flip ? .pi : 0); hpNode.isHidden = !hpOn
    }
}

// MARK: Joystick
final class JoystickView: UIView {
    private let knob = UIView(); private var t: UITouch?; var onMove: ((Float, Float, Bool) -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame); backgroundColor = UIColor(white: 0.08, alpha: 0.42)
        layer.cornerRadius = frame.width*0.5; layer.borderWidth = 2; layer.borderColor = UIColor(white: 1, alpha: 0.32).cgColor
        knob.frame = CGRect(x: 0, y: 0, width: 52, height: 52); knob.center = .init(x: bounds.midX, y: bounds.midY)
        knob.backgroundColor = UIColor(white: 1, alpha: 0.72); knob.layer.cornerRadius = 26; addSubview(knob)
    }
    required init?(coder: NSCoder) { fatalError() }
    private func upd(_ p: CGPoint) {
        let c = CGPoint(x: bounds.midX, y: bounds.midY), r = bounds.width*0.38
        var dx = p.x - c.x, dy = p.y - c.y; let d = hypot(dx, dy); if d > r { dx = dx/d*r; dy = dy/d*r }
        knob.center = .init(x: c.x+dx, y: c.y+dy); let nx = Float(dx/r), ny = Float(-dy/r); onMove?(ny, nx, hypot(nx, ny) > 0.85)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { if t == nil, let x = touches.first { t = x; upd(x.location(in: self)) } }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let x = t, touches.contains(x) { upd(x.location(in: self)) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let x = t, touches.contains(x) { t = nil; reset() } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { if let x = t, touches.contains(x) { t = nil; reset() } }
    func reset() { knob.center = .init(x: bounds.midX, y: bounds.midY); onMove?(0, 0, false) }
}

// MARK: Main Controller
final class GameViewController: UIViewController {
    private let scene = SCNScene(), scnView = SCNView(), camYaw = SCNNode(), camNode = SCNNode()
    private let keyNode = SCNNode(), hemiNode = SCNNode(), rimNode = SCNNode(), groundNode = SCNNode()
    private let tex = TexPack(), sfx = SoundFx()
    private var tpl: SoldierTpl?, shaderMod: String?, hands: HandsRaw?, map: MapData?, vm: Viewmodel?
    private var bots: [Bot] = [], tracers: [(SCNNode, Float)] = [], sparks: [(SCNNode, SIMD3<Float>, Float)] = []
    private var phase = 0, loadout = LoadoutData(), hudS = HudSettings(), gfxS = GfxSettings()
    private var wep: WeaponId = .rifle, ammo: [WeaponId: (Int, Int)] = [:], pose: BotPose = .patrol, flip = false
    private var dl: CADisplayLink?, lastT: CFTimeInterval = 0, el: Float = 0
    private var pPos = SIMD3<Float>(0, 1.62, 11.2), pVel = SIMD3<Float>(0,0,0), vOff: Float = 0, vVel: Float = 0
    private var grounded = true, crouch = false, eyeY: Float = 1.62, yaw: Float = 0, pitch: Float = -0.025, tYaw: Float = 0, tPitch: Float = -0.025, prY: Float = 0, prP: Float = -0.025
    private var mF: Float = 0, mR: Float = 0, mSp = false, fireHeld = false, semiDone = false, fireCD: Float = 0, aim = false, reload = false, rlT: Float = 0
    private var pHP = 100, pAlive = true, pResT: Float = 0, kills = 0, lastSp = -1, dmgF: Float = 0, hitA: Float = 0, hitHd = false, editing = false
    private var lookT: UITouch?, lastLP = CGPoint.zero

    private let lobbyV = UIView(), loadV = UIView(), loadFill = UIView(), hudV = UIView(), drawerV = UIView()
    private let topLbl = UILabel(), hpFill = UIView(), hpLbl = UILabel(), ammoLbl = UILabel(), dmgV = UIView(), resLbl = UILabel()
    private let crossV = UIView(), hitLbl = UILabel(), doneBtn = UIButton(type: .system), dStack = UIStackView()
    private var joy: JoystickView!, ctrls: [HudControlId: UIView] = [:], mBtns: [MapId: UIButton] = [:], cBtns: [CharacterId: UIButton] = [:], wBtns: [WeaponId: UIButton] = [:], botLbl = UILabel()
    private var dTab = 0

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = UIColor(hex: 0x1A2128); view.isMultipleTouchEnabled = true
        let ud = UserDefaults.standard
        if let d = ud.data(forKey: "tfps_l"), let v = try? JSONDecoder().decode(LoadoutData.self, from: d) { loadout = v }
        if let d = ud.data(forKey: "tfps_h"), let v = try? JSONDecoder().decode(HudSettings.self, from: d) { hudS = v }
        if let d = ud.data(forKey: "tfps_g"), let v = try? JSONDecoder().decode(GfxSettings.self, from: d) { gfxS = v }
        setupScene(); setupHud(); setupLobby(); setupLoading(); setupDrawer()
        applyGfx(); applyHud(); applyMap(MapId(rawValue: loadout.map) ?? .shoothouse); showPhase(0)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let s = GLBLoader.load(), m = s.map { GLBLoader.metalShader(minY: $0.minY, H: $0.h) }, h = HandsLoader.load()
            DispatchQueue.main.async {
                guard let self = self else { return }; self.tpl = s; self.shaderMod = m; self.hands = h
                if self.phase != 0 { self.rebuildVM(); self.spawnBots(self.loadout.bots) }
            }
        }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:))); link.add(to: .main, forMode: .common); dl = link
    }
    deinit { dl?.invalidate(); sfx.stop() }
    private func save() {
        let ud = UserDefaults.standard
        if let d = try? JSONEncoder().encode(loadout) { ud.set(d, forKey: "tfps_l") }
        if let d = try? JSONEncoder().encode(hudS) { ud.set(d, forKey: "tfps_h") }
        if let d = try? JSONEncoder().encode(gfxS) { ud.set(d, forKey: "tfps_g") }
    }

    private func setupScene() {
        scnView.frame = view.bounds; scnView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scnView.scene = scene; scnView.preferredFramesPerSecond = 60; scnView.isMultipleTouchEnabled = true; view.addSubview(scnView)
        let cam = SCNCamera(); cam.zNear = 0.05; cam.zFar = 160; cam.fieldOfView = 66
        camNode.camera = cam; camYaw.addChildNode(camNode); scene.rootNode.addChildNode(camYaw)
        let hl = SCNLight(); hl.type = .ambient; hl.color = UIColor(hex: 0xCCE0F5); hemiNode.light = hl; scene.rootNode.addChildNode(hemiNode)
        let kl = SCNLight(); kl.type = .directional; kl.shadowMode = .deferred; kl.shadowSampleCount = 4; kl.shadowRadius = 2.2; kl.orthographicScale = 28; kl.zNear = 1; kl.zFar = 65
        keyNode.light = kl; scene.rootNode.addChildNode(keyNode)
        let rl = SCNLight(); rl.type = .directional; rimNode.light = rl; rimNode.position = .init(-18, 12, -16); rimNode.look(at: .init(0,0,0)); scene.rootNode.addChildNode(rimNode)
        let gg = SCNPlane(width: 180, height: 180); let gm = pbrMat(img: tex.ground, r: 0.92); gm.diffuse.contentsTransform = SCNMatrix4MakeScale(45, 45, 1); gg.materials = [gm]
        groundNode.geometry = gg; groundNode.eulerAngles.x = -.pi*0.5; scene.rootNode.addChildNode(groundNode)
        let tm = SCNMaterial(); tm.lightingModel = .constant; tm.diffuse.contents = UIColor(hex: 0xFFE89A)
        for _ in 0..<6 { let n = SCNNode(geometry: SCNBox(width: 0.025, height: 0.025, length: 1, chamferRadius: 0)); n.geometry?.materials = [tm]; n.isHidden = true; scene.rootNode.addChildNode(n); tracers.append((n, 0)) }
        let sm = SCNMaterial(); sm.lightingModel = .constant; sm.diffuse.contents = UIColor(hex: 0xFFB85C)
        for _ in 0..<20 { let n = SCNNode(geometry: SCNBox(width: 0.05, height: 0.05, length: 0.05, chamferRadius: 0)); n.geometry?.materials = [sm]; n.isHidden = true; scene.rootNode.addChildNode(n); sparks.append((n, .init(0,0,0), 0)) }
    }

    private func applyMap(_ id: MapId) {
        map?.root.removeFromParentNode(); let md = MapBuilder.build(id, tex); scene.rootNode.addChildNode(md.root); map = md
        let t = md.theme; scene.background.contents = UIColor(hex: t.sky); scene.fogColor = UIColor(hex: t.sky)
        scene.fogStartDistance = t.night ? 12 : 24; scene.fogEndDistance = t.night ? 62 : 95
        hemiNode.light?.intensity = t.hemi; keyNode.light?.color = UIColor(hex: t.keyCol); keyNode.light?.intensity = t.keyInt; keyNode.position = t.keyPos; keyNode.look(at: .init(0,0,0))
        rimNode.light?.color = UIColor(hex: t.rimCol); rimNode.light?.intensity = t.rimInt
        groundNode.geometry?.firstMaterial?.multiply.contents = UIColor(hex: t.ground)
        topLbl.textColor = t.night ? .white : UIColor(hex: 0x18222C); lastSp = -1
    }
    private func rebuildVM() {
        vm?.root.removeFromParentNode(); let r = Viewmodel(tex, CharacterId(rawValue: loadout.char) ?? .ranger, hands); camNode.addChildNode(r.root); r.set(wep); vm = r
    }
    private func spawnBots(_ count: Int) {
        bots.forEach { $0.root.removeFromParentNode() }; bots.removeAll(); guard let md = map else { return }
        for i in 0..<max(1, min(6, count)) {
            let b = Bot(tpl, tex, shaderMod), wp = md.wps[i % md.wps.count]
            b.pos = .init(wp.0, 0, wp.1); b.yaw = atan2(pPos.x - wp.0, pPos.z - wp.1); b.wp = (i+1) % md.wps.count
            b.hpOn = hudS.showBotHp; b.drawHp(true); b.root.simdPosition = b.pos; b.root.eulerAngles.y = b.yaw
            scene.rootNode.addChildNode(b.root); bots.append(b)
        }
    }
    private func pickSpawn() {
        guard let md = map, !md.spawns.isEmpty else { return }
        var best = 0, score: Float = -1
        for (i, sp) in md.spawns.enumerated() where i != lastSp || md.spawns.count == 1 {
            let minD = bots.filter { $0.alive }.map { hypot(sp.0 - $0.pos.x, sp.1 - $0.pos.z) }.min() ?? 99
            let sc = minD + Float.random(in: 0...4); if sc > score { score = sc; best = i }
        }
        lastSp = best; let sp = md.spawns[best]
        pPos = .init(sp.0, 1.62, sp.1); yaw = sp.2; tYaw = sp.2; pitch = -0.025; tPitch = -0.025; vOff = 0; vVel = 0; grounded = true; crouch = false; eyeY = 1.62
    }
    private func startMatch() {
        save(); kills = 0; pHP = 100; pAlive = true; aim = false; reload = false; fireHeld = false
        wep = WeaponId(rawValue: loadout.wep) ?? .rifle; for w in WeaponId.allCases { ammo[w] = (w.maxAmmo, w.reserve) }
        applyMap(MapId(rawValue: loadout.map) ?? .shoothouse); rebuildVM(); pickSpawn(); spawnBots(loadout.bots); showPhase(1)
        loadFill.frame.size.width = 0
        UIView.animate(withDuration: 3.4) { self.loadFill.frame.size.width = 280 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in if self?.phase == 1 { self?.showPhase(2) } }
    }
    private func showPhase(_ p: Int) {
        phase = p; lobbyV.isHidden = p != 0; loadV.isHidden = p != 1; hudV.isHidden = p != 2
        drawerV.isHidden = true; editing = false; doneBtn.isHidden = true; joy?.reset(); lookT = nil; fireHeld = false
        if p == 0 { refreshLobby() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        if lastT == 0 { lastT = link.timestamp; return }
        let dt = clampF(Float(link.timestamp - lastT), 0.001, 0.05); lastT = link.timestamp; el += dt
        SCNTransaction.begin(); SCNTransaction.disableActions = true; step(dt); SCNTransaction.commit()
    }
    private func step(_ dt: Float) {
        if phase == 0 { let a = el*0.14; camYaw.position = .init(sin(a)*14, 7.5, cos(a)*14); camYaw.eulerAngles = .init(0, a, 0); camNode.eulerAngles = .init(-0.36, 0, 0); return }
        if phase == 1 { camYaw.simdPosition = .init(pPos.x, 1.62, pPos.z); camYaw.eulerAngles = .init(0, yaw, 0); camNode.eulerAngles = .init(pitch, 0, 0); vm?.update(dt, el, 0, 0, 0, false, false); return }
        if !pAlive {
            pResT -= dt; eyeY = dampF(eyeY, 0.42, 6, dt); resLbl.isHidden = false; resLbl.text = "ถูกกำจัด · เกิดใหม่ใน \(max(0, Int(ceil(pResT))))s"
            if pResT <= 0 { pAlive = true; pHP = 100; pickSpawn(); for w in WeaponId.allCases { ammo[w] = (w.maxAmmo, w.reserve) }; resLbl.isHidden = true }
        } else { resLbl.isHidden = true; eyeY = dampF(eyeY, crouch ? 1.02 : 1.62, 11, dt) }
        yaw = dampF(yaw, tYaw, 24, dt); pitch = dampF(pitch, tPitch, 24, dt)
        let lx = (yaw - prY)/dt, ly = (pitch - prP)/dt; prY = yaw; prP = pitch
        let spd: Float = !pAlive ? 0 : (crouch ? 2.55 : (mSp && !aim ? 7.2 : 4.6))
        var wish = SIMD3<Float>(-sin(yaw), 0, -cos(yaw))*mF + SIMD3<Float>(cos(yaw), 0, -sin(yaw))*mR
        if simd_length_squared(wish) > 1 { wish = simd_normalize(wish) }
        pVel.x = dampF(pVel.x, wish.x*spd, grounded ? 14 : 4, dt); pVel.z = dampF(pVel.z, wish.z*spd, grounded ? 14 : 4, dt)
        pPos.x += pVel.x*dt; pPos.z += pVel.z*dt; if let md = map { collide(&pPos, 0.42, md.cols, md.half) }
        if !grounded || vVel > 0 { vVel -= 17.5*dt; vOff += vVel*dt; if vOff <= 0 { vOff = 0; vVel = 0; grounded = true } }
        camYaw.simdPosition = .init(pPos.x, eyeY + vOff, pPos.z); camYaw.eulerAngles = .init(0, yaw, 0); camNode.eulerAngles = .init(pitch, 0, dmgF*0.03*sin(el*42))
        if let c = camNode.camera { let tf: CGFloat = aim ? wep.adsFov : 66; c.fieldOfView += (tf - c.fieldOfView)*CGFloat(min(1, dt*12)) }
        if rlT > 0 { rlT -= dt; if rlT <= 0 { reload = false; if var st = ammo[wep] { let k = min(wep.maxAmmo - st.0, st.1); st.0 += k; st.1 -= k; ammo[wep] = st } } }
        if fireCD > 0 { fireCD -= dt }
        if pAlive && fireHeld && !reload && fireCD <= 0 && (wep.isAuto || !semiDone) { fireShot() }
        vm?.update(dt, el, clampF(hypot(pVel.x, pVel.z)/4.6, 0, 1.3), lx, ly, aim, reload)
        stepBots(dt)
        for i in 0..<tracers.count where tracers[i].1 > 0 { tracers[i].1 -= dt; if tracers[i].1 <= 0 { tracers[i].0.isHidden = true } }
        for i in 0..<sparks.count where sparks[i].2 > 0 { sparks[i].2 -= dt; if sparks[i].2 <= 0 { sparks[i].0.isHidden = true } else { sparks[i].1.y -= 12*dt; sparks[i].0.simdPosition += sparks[i].1*dt } }
        dmgF = max(0, dmgF - dt*1.9); dmgV.alpha = CGFloat(dmgF*0.7); hitA = max(0, hitA - dt*5); hitLbl.alpha = CGFloat(hitA); hitLbl.textColor = hitHd ? UIColor(hex: 0xEF4444) : .white
        topLbl.isHidden = !hudS.showTop; topLbl.text = "\(map?.id.name ?? "")  |  บอท \(bots.filter { $0.alive }.count)/\(bots.count)  |  สังหาร \(kills)"
        hpFill.frame.size.width = 146 * CGFloat(clampF(Float(pHP)/100, 0, 1)); hpFill.backgroundColor = UIColor(hex: pHP > 50 ? 0x22C55E : (pHP > 25 ? 0xF59E0B : 0xEF4444))
        hpLbl.text = "\(pHP)"; ammoLbl.text = wep.isMelee ? "มีด" : (reload ? "รีโหลด..." : "\(ammo[wep]?.0 ?? 0) / \(ammo[wep]?.1 ?? 0)")
    }

    private func fireShot() {
        guard pAlive, !reload else { return }
        if wep.isMelee {
            fireCD = wep.cd; semiDone = true; vm?.fire(); sfx.gun(.knife)
            let o = camNode.simdWorldPosition, d = camNode.simdWorldFront, wd = wallDist(o, d, 2.95)
            if let h = botHit(o, d, wd) { dmgBot(h.0, h.2 ? wep.hDmg : wep.dmg, h.2); spark(h.1, 4) }; return
        }
        guard var st = ammo[wep] else { return }; if st.0 <= 0 { startReload(); return }
        st.0 -= 1; ammo[wep] = st; fireCD = wep.cd; if !wep.isAuto { semiDone = true }; vm?.fire(); sfx.gun(wep)
        let ks: Float = (crouch ? 0.68 : 1) * (aim ? 0.55 : 1)
        tPitch = clampF(tPitch + wep.recP*ks, -1.35, 1.35); tYaw += Float.random(in: -0.5...0.5)*wep.recY*ks
        let o = camNode.simdWorldPosition, fw = camNode.simdWorldFront, rt = camNode.simdWorldRight, up = camNode.simdWorldUp
        let sm: Float = (aim ? 0.45 : 1) * (crouch ? 0.72 : 1); var tEnd = o + fw*36
        for i in 0..<wep.pellets {
            let dir = simd_normalize(fw + rt*Float.random(in: -1...1)*wep.spread*sm + up*Float.random(in: -1...1)*wep.spread*sm)
            let wd = wallDist(o, dir, 80)
            if let h = botHit(o, dir, wd) { dmgBot(h.0, h.2 ? wep.hDmg : wep.dmg, h.2); spark(h.1, 3); if i == 0 { tEnd = h.1 } }
            else { let pt = o + dir*min(wd, 40); if wd < 79 { spark(pt, 2) }; if i == 0 { tEnd = pt } }
        }
        if let m = vm?.muzzle.simdWorldPosition { tracer(m, tEnd, 0.045) }
        if st.0 == 0 && st.1 > 0 { startReload() }
    }
    private func startReload() { guard !reload, !wep.isMelee, let s = ammo[wep], s.0 < wep.maxAmmo, s.1 > 0 else { return }; reload = true; aim = false; rlT = wep.reload; sfx.reload() }
    private func wallDist(_ o: SIMD3<Float>, _ d: SIMD3<Float>, _ mD: Float) -> Float {
        var b = mD; for c in map?.cols ?? [] { if let t = rayAABB(o, d, .init(c.minX, 0, c.minZ), .init(c.maxX, c.maxY, c.maxZ), b) { b = t } }; return b
    }
    private func botHit(_ o: SIMD3<Float>, _ d: SIMD3<Float>, _ mD: Float) -> (Bot, SIMD3<Float>, Bool)? {
        var best: Bot?, bd = mD, hd = false
        for b in bots where b.alive {
            let cs = cos(-b.yaw), sn = sin(-b.yaw), r = o - b.pos
            let lo = SIMD3<Float>(r.x*cs + r.z*sn, r.y, -r.x*sn + r.z*cs), ld = SIMD3<Float>(d.x*cs + d.z*sn, d.y, -d.x*sn + d.z*cs)
            if let th = rayAABB(lo, ld, .init(-0.18,1.44,-0.18), .init(0.18,1.8,0.18), bd) { bd = th; best = b; hd = true }
            else if let tb = rayAABB(lo, ld, .init(-0.34,0,-0.22), .init(0.34,1.45,0.22), bd) { bd = tb; best = b; hd = false }
        }
        return best.map { ($0, o + d*bd, hd) }
    }
    private func dmgBot(_ b: Bot, _ d: Int, _ hd: Bool) {
        guard b.alive else { return }; b.hitF = 1; if hd { b.hfl = 1; b.fl = 0.45 } else { b.fl = 1 }
        if pose != .tpose { b.los = max(b.los, 1.8); b.aim = true }; sfx.hit(hd); hitA = 1; hitHd = hd
        b.hp = max(0, b.hp - d); b.drawHp(true)
        if b.hp <= 0 { b.alive = false; b.rTimer = 2.6; b.speed = 0; b.aim = false; b.dP = 0; kills += 1; sfx.kill() }
    }
    private func stepBots(_ dt: Float) {
        guard let md = map else { return }
        for (i, b) in bots.enumerated() {
            if !b.alive {
                b.rTimer -= dt; if b.rTimer < 0.65 { b.root.isHidden = true }; b.update(dt, el, pose, flip)
                if b.rTimer <= 0 {
                    let cs = md.wps.filter { hypot($0.0 - pPos.x, $0.1 - pPos.z) >= 5 }, wp = (cs.isEmpty ? md.wps : cs).randomElement() ?? (0,0)
                    b.pos = .init(wp.0, 0, wp.1); b.hp = 100; b.trail = 100; b.alive = true; b.dP = 0; b.aim = false; b.aBlend = 0; b.los = 0; b.root.isHidden = false; b.drawHp(true)
                }; continue
            }
            if pose == .tpose { b.aim = false; b.speed = 0; b.los = 0; b.update(dt, el, .tpose, flip); continue }
            let dxP = pPos.x - b.pos.x, dzP = pPos.z - b.pos.z, dP = hypot(dxP, dzP)
            var see = false
            if pAlive && dP <= 26 && dP >= 0.4 {
                let be = SIMD3<Float>(b.pos.x, 1.48, b.pos.z), pe = SIMD3<Float>(pPos.x, eyeY + vOff - 0.14, pPos.z), ln = simd_length(pe - be)
                if ln > 0.1 { see = wallDist(be, (pe - be)/ln, ln - 0.25) >= ln - 0.26 }
            }
            if see { b.los = 1.15 } else if b.los > 0 { b.los = max(0, b.los - dt) }
            if pAlive && b.los > 0 {
                b.aim = true; b.speed = dampF(b.speed, 0, 10, dt); let df = normDiff(atan2(dxP, dzP), b.yaw); b.yaw += df*min(1, dt*6.8); b.update(dt, el, pose, flip)
                if b.fCD > 0 { b.fCD -= dt }; if b.bPause > 0 { b.bPause -= dt }
                if see && b.aBlend >= 0.82 && abs(df) < 0.34 && b.bPause <= 0 && b.fCD <= 0 {
                    b.rfT = 0.065; b.rec = 1; b.rFlash.isHidden = false; sfx.bot(dP)
                    let mp = b.muz.simdWorldPosition, pe = SIMD3<Float>(pPos.x, eyeY + vOff - 0.22, pPos.z)
                    let hc = clampF(0.60 - dP*0.017, 0.16, 0.56)*(crouch ? 0.72 : 1)*(hypot(pVel.x, pVel.z) > 2 ? 0.78 : 1)
                    if Float.random(in: 0...1) < hc {
                        tracer(mp, pe, 0.07); pHP = max(0, pHP - Int.random(in: 8...11)); dmgF = min(1, dmgF + 0.72)
                        if pHP <= 0 { pAlive = false; pResT = 2.5; fireHeld = false; aim = false; reload = false; sfx.death() } else { sfx.hurt() }
                    } else { tracer(mp, pe + .init(Float.random(in: -0.8...0.8), Float.random(in: -0.3...0.4), 0), 0.07) }
                    b.bLeft -= 1; if b.bLeft <= 0 { b.bLeft = 3; b.bPause = 1.25 + Float.random(in: 0...0.7) } else { b.fCD = 0.21 + Float.random(in: 0...0.06) }
                }; continue
            }
            b.aim = false; if pose == .idle { b.speed = dampF(b.speed, 0, 10, dt); b.update(dt, el, .idle, flip); continue }
            if b.pTimer > 0 { b.pTimer -= dt; b.speed = dampF(b.speed, 0, 8, dt); b.update(dt, el, .patrol, flip); continue }
            let wp = md.wps[b.wp % md.wps.count], dx = wp.0 - b.pos.x, dz = wp.1 - b.pos.z, d = hypot(dx, dz)
            if d < 0.35 { b.wp = (b.wp + 1 + (i % 2)) % md.wps.count; b.pTimer = 0.9 + Float.random(in: 0...1.1); b.update(dt, el, .patrol, flip); continue }
            let df = normDiff(atan2(dx, dz), b.yaw); b.yaw += df*min(1, dt*4.8); b.speed = dampF(b.speed, 1.18*max(0.25, cos(df)), 7, dt)
            let st = min(d, b.speed*dt); b.pos.x += dx/d*st; b.pos.z += dz/d*st
            for (j, o) in bots.enumerated() where j != i && o.alive {
                let sx = b.pos.x - o.pos.x, sz = b.pos.z - o.pos.z, sd = hypot(sx, sz)
                if sd < 1.25 && sd > 0.001 { let k = (1.25 - sd)*0.5; b.pos.x += sx/sd*k; b.pos.z += sz/sd*k }
            }
            collide(&b.pos, 0.55, md.cols, md.half); b.update(dt, el, .patrol, flip)
        }
    }
    private func tracer(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) {
        guard let i = tracers.firstIndex(where: { $0.1 <= 0 }) else { return }
        let l = simd_length(b - a); guard l > 0.05 else { return }
        tracers[i].0.simdPosition = (a + b)*0.5; tracers[i].0.scale = .init(1, 1, l); tracers[i].0.simdLook(at: b); tracers[i].0.isHidden = false; tracers[i].1 = t
    }
    private func spark(_ pt: SIMD3<Float>, _ n: Int) {
        var c = 0; for i in 0..<sparks.count where sparks[i].2 <= 0 && c < n { sparks[i].0.simdPosition = pt; sparks[i].0.isHidden = false; sparks[i].1 = .init(Float.random(in: -2...2), Float.random(in: 1...3.8), Float.random(in: -2...2)); sparks[i].2 = 0.28; c += 1 }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard phase == 2, !editing, drawerV.isHidden else { return }
        for t in touches where t.view === scnView && lookT == nil { lookT = t; lastLP = t.location(in: scnView) }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = lookT, touches.contains(t) else { return }
        let p = t.location(in: scnView), s: Float = aim ? 0.0024 : 0.0046
        tYaw -= Float(p.x - lastLP.x)*s; tPitch = clampF(tPitch - Float(p.y - lastLP.y)*s, -1.35, 1.35); lastLP = p
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = lookT, touches.contains(t) { lookT = nil } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = lookT, touches.contains(t) { lookT = nil } }

    // MARK: UI — Lobby, Loading, HUD, Drawer
    private func setupLobby() {
        lobbyV.frame = view.bounds; lobbyV.autoresizingMask = [.flexibleWidth, .flexibleHeight]; lobbyV.backgroundColor = UIColor(hex: 0x0E141B, alpha: 0.72); view.addSubview(lobbyV)
        let card = UIView(); card.backgroundColor = UIColor(hex: 0x151D26, alpha: 0.94); card.layer.cornerRadius = 10; card.layer.borderWidth = 1; card.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false; lobbyV.addSubview(card)
        let st = UIStackView(); st.axis = .vertical; st.spacing = 8; st.translatesAutoresizingMaskIntoConstraints = false; card.addSubview(st)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: lobbyV.centerXAnchor), card.centerYAnchor.constraint(equalTo: lobbyV.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 560), st.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            st.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12), st.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14), st.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14)
        ])
        let tl = UILabel(); tl.text = "TACTICAL RANGE FPS"; tl.textColor = .white; tl.font = .systemFont(ofSize: 18, weight: .black); st.addArrangedSubview(tl)
        let mr = UIStackView(); mr.spacing = 6; mr.distribution = .fillEqually
        for id in MapId.allCases { let b = mkBtn(id.name); b.addAction(UIAction { [weak self] _ in self?.loadout.map = id.rawValue; self?.applyMap(id); self?.refreshLobby() }, for: .touchUpInside); mBtns[id] = b; mr.addArrangedSubview(b) }
        st.addArrangedSubview(mr)
        let cr = UIStackView(); cr.spacing = 6; cr.distribution = .fillEqually
        for id in CharacterId.allCases { let b = mkBtn(id.name); b.addAction(UIAction { [weak self] _ in self?.loadout.char = id.rawValue; self?.refreshLobby() }, for: .touchUpInside); cBtns[id] = b; cr.addArrangedSubview(b) }
        st.addArrangedSubview(cr)
        let wr = UIStackView(); wr.spacing = 6; wr.distribution = .fillEqually
        for id in WeaponId.allCases { let b = mkBtn(id.label); b.addAction(UIAction { [weak self] _ in self?.loadout.wep = id.rawValue; self?.refreshLobby() }, for: .touchUpInside); wBtns[id] = b; wr.addArrangedSubview(b) }
        st.addArrangedSubview(wr)
        let br = UIStackView(); br.spacing = 8
        let mn = mkBtn("−"); mn.addAction(UIAction { [weak self] _ in guard let s = self else { return }; s.loadout.bots = max(1, s.loadout.bots-1); s.refreshLobby() }, for: .touchUpInside)
        let pl = mkBtn("+"); pl.addAction(UIAction { [weak self] _ in guard let s = self else { return }; s.loadout.bots = min(6, s.loadout.bots+1); s.refreshLobby() }, for: .touchUpInside)
        botLbl.textColor = .white; botLbl.textAlignment = .center; botLbl.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        let go = mkBtn("เข้าสู่สนาม"); go.backgroundColor = UIColor(hex: 0xE06A26); go.addAction(UIAction { [weak self] _ in self?.startMatch() }, for: .touchUpInside)
        [mn, botLbl, pl, go].forEach { br.addArrangedSubview($0) }; st.addArrangedSubview(br)
    }
    private func refreshLobby() {
        for (id, b) in mBtns { b.backgroundColor = UIColor(hex: loadout.map == id.rawValue ? id.accent : 0x26313D) }
        for (id, b) in cBtns { b.backgroundColor = UIColor(hex: loadout.char == id.rawValue ? id.sleeve : 0x26313D) }
        for (id, b) in wBtns { b.backgroundColor = UIColor(hex: loadout.wep == id.rawValue ? 0xD97706 : 0x26313D) }
        botLbl.text = "บอท \(loadout.bots) ตัว"
    }
    private func setupLoading() {
        loadV.frame = view.bounds; loadV.autoresizingMask = [.flexibleWidth, .flexibleHeight]; loadV.backgroundColor = UIColor(hex: 0x0F151C); view.addSubview(loadV)
        let l = UILabel(frame: CGRect(x: 0, y: view.bounds.midY - 36, width: view.bounds.width, height: 32)); l.autoresizingMask = [.flexibleWidth, .flexibleTopMargin, .flexibleBottomMargin]
        l.text = "LOADING..."; l.textColor = .white; l.textAlignment = .center; l.font = .monospacedSystemFont(ofSize: 22, weight: .black); loadV.addSubview(l)
        let tr = UIView(frame: CGRect(x: view.bounds.midX - 140, y: view.bounds.midY + 6, width: 280, height: 6)); tr.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        tr.backgroundColor = UIColor(white: 1, alpha: 0.14); tr.layer.cornerRadius = 3; tr.clipsToBounds = true; loadFill.frame = CGRect(x: 0, y: 0, width: 0, height: 6); loadFill.backgroundColor = UIColor(hex: 0xE06A26); tr.addSubview(loadFill); loadV.addSubview(tr)
    }
    private func setupHud() {
        hudV.frame = view.bounds; hudV.autoresizingMask = [.flexibleWidth, .flexibleHeight]; hudV.isMultipleTouchEnabled = true; view.addSubview(hudV)
        dmgV.frame = hudV.bounds; dmgV.autoresizingMask = [.flexibleWidth, .flexibleHeight]; dmgV.backgroundColor = UIColor(hex: 0xDC2626, alpha: 0.55); dmgV.alpha = 0; dmgV.isUserInteractionEnabled = false; hudV.addSubview(dmgV)
        topLbl.frame = CGRect(x: 18, y: 12, width: 320, height: 22); topLbl.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold); hudV.addSubview(topLbl)
        let hpBg = UIView(frame: CGRect(x: 18, y: 38, width: 146, height: 14)); hpBg.backgroundColor = UIColor(white: 0.05, alpha: 0.7); hpBg.layer.cornerRadius = 3; hpFill.frame = hpBg.bounds; hpFill.layer.cornerRadius = 3; hpBg.addSubview(hpFill); hudV.addSubview(hpBg)
        hpLbl.frame = CGRect(x: 170, y: 35, width: 44, height: 20); hpLbl.textColor = .white; hpLbl.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold); hudV.addSubview(hpLbl)
        let sb = mkBtn("ตั้งค่า"); sb.frame = CGRect(x: view.bounds.width - 90, y: 12, width: 72, height: 34); sb.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]; sb.backgroundColor = UIColor(white: 0.08, alpha: 0.65); sb.addAction(UIAction { [weak self] _ in self?.drawerV.isHidden.toggle(); self?.renderTab() }, for: .touchUpInside); hudV.addSubview(sb)
        ammoLbl.frame = CGRect(x: view.bounds.width - 150, y: 50, width: 132, height: 24); ammoLbl.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]; ammoLbl.textAlignment = .right; ammoLbl.textColor = .white; ammoLbl.font = .monospacedDigitSystemFont(ofSize: 17, weight: .black); hudV.addSubview(ammoLbl)
        doneBtn.setTitle("เสร็จสิ้นการย้ายปุ่ม", for: .normal); doneBtn.backgroundColor = UIColor(hex: 0x22C55E); doneBtn.setTitleColor(.white, for: .normal); doneBtn.layer.cornerRadius = 6; doneBtn.frame = CGRect(x: view.bounds.midX - 85, y: 12, width: 170, height: 34); doneBtn.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin]; doneBtn.isHidden = true; doneBtn.addAction(UIAction { [weak self] _ in self?.editing = false; self?.doneBtn.isHidden = true; self?.applyHud() }, for: .touchUpInside); hudV.addSubview(doneBtn)
        crossV.frame = CGRect(x: 0, y: 0, width: 28, height: 28); crossV.center = hudV.center; crossV.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]; crossV.isUserInteractionEnabled = false; hudV.addSubview(crossV)
        hitLbl.frame = CGRect(x: 0, y: 0, width: 32, height: 32); hitLbl.center = hudV.center; hitLbl.autoresizingMask = crossV.autoresizingMask; hitLbl.text = "✕"; hitLbl.textAlignment = .center; hitLbl.font = .systemFont(ofSize: 22, weight: .bold); hitLbl.alpha = 0; hitLbl.isUserInteractionEnabled = false; hudV.addSubview(hitLbl)
        resLbl.frame = CGRect(x: 0, y: 0, width: 300, height: 36); resLbl.center = .init(x: hudV.bounds.midX, y: hudV.bounds.midY - 56); resLbl.autoresizingMask = crossV.autoresizingMask; resLbl.textAlignment = .center; resLbl.textColor = UIColor(hex: 0xFCA5A5); resLbl.font = .systemFont(ofSize: 18, weight: .black); resLbl.isHidden = true; hudV.addSubview(resLbl)

        joy = JoystickView(frame: CGRect(x: 0, y: 0, width: 132, height: 132)); joy.onMove = { [weak self] f, r, s in self?.mF = f; self?.mR = r; self?.mSp = s }; hudV.addSubview(joy); ctrls[.joystick] = joy
        let wb = UIStackView(frame: CGRect(x: 0, y: 0, width: 256, height: 36)); wb.spacing = 6; wb.distribution = .fillEqually
        for w in WeaponId.allCases { let b = mkBtn(w.label); b.backgroundColor = UIColor(white: 0.08, alpha: 0.65); b.addAction(UIAction { [weak self] _ in guard let s = self, !s.editing else { return }; s.wep = w; s.reload = false; s.vm?.set(w) }, for: .touchUpInside); wb.addArrangedSubview(b) }
        hudV.addSubview(wb); ctrls[.weapons] = wb
        func cb(_ id: HudControlId, _ t: String, _ sz: CGFloat, _ bg: UIColor) -> UIButton {
            let b = UIButton(type: .system); b.setTitle(t, for: .normal); b.setTitleColor(.white, for: .normal); b.backgroundColor = bg; b.layer.cornerRadius = sz*0.5; b.layer.borderWidth = 1.5; b.titleLabel?.font = .systemFont(ofSize: 13, weight: .black); b.frame = CGRect(x: 0, y: 0, width: sz, height: sz); hudV.addSubview(b); ctrls[id] = b; return b
        }
        let fB = cb(.fire, "ยิง", 84, UIColor(hex: 0xDC2626, alpha: 0.78))
        fB.addAction(UIAction { [weak self] _ in guard let s = self, !s.editing else { return }; s.fireHeld = true; s.semiDone = false }, for: .touchDown)
        fB.addAction(UIAction { [weak self] _ in self?.fireHeld = false; self?.semiDone = false }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        cb(.aim, "เล็ง", 60, UIColor(white: 0.1, alpha: 0.65)).addAction(UIAction { [weak self] _ in guard let s = self, !s.editing, !s.wep.isMelee else { return }; s.aim.toggle() }, for: .touchUpInside)
        cb(.reload, "R", 54, UIColor(white: 0.1, alpha: 0.65)).addAction(UIAction { [weak self] _ in guard let s = self, !s.editing else { return }; s.startReload() }, for: .touchUpInside)
        cb(.jump, "โดด", 58, UIColor(white: 0.1, alpha: 0.65)).addAction(UIAction { [weak self] _ in guard let s = self, !s.editing, s.grounded, s.pAlive else { return }; s.vVel = 6.0; s.grounded = false; s.crouch = false }, for: .touchUpInside)
        cb(.crouch, "ย่อ", 54, UIColor(white: 0.1, alpha: 0.65)).addAction(UIAction { [weak self] _ in guard let s = self, !s.editing else { return }; s.crouch.toggle() }, for: .touchUpInside)
        for (id, v) in ctrls { let g = UIPanGestureRecognizer(target: self, action: #selector(dragCtrl(_:))); g.name = id.rawValue; v.addGestureRecognizer(g) }
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); applyHud() }
    @objc private func dragCtrl(_ g: UIPanGestureRecognizer) {
        guard editing, let v = g.view, let raw = g.name, let id = HudControlId(rawValue: raw) else { return }
        let d = g.translation(in: hudV); v.center = .init(x: max(36, min(view.bounds.width-36, v.center.x+d.x)), y: max(36, min(view.bounds.height-36, v.center.y+d.y))); g.setTranslation(.zero, in: hudV)
        if g.state == .ended || g.state == .cancelled { hudS.pos[id.rawValue] = HudPos(x: Float(v.center.x/view.bounds.width), y: Float(v.center.y/view.bounds.height)); save() }
    }
    private func applyHud() {
        let w = max(1, view.bounds.width), h = max(1, view.bounds.height)
        let defs: [HudControlId: CGPoint] = [.joystick: .init(x: 96, y: h-98), .weapons: .init(x: w*0.5, y: h-34), .fire: .init(x: w-82, y: h-104), .aim: .init(x: w-166, y: h-134), .jump: .init(x: w-76, y: h-196), .reload: .init(x: w-178, y: h-56), .crouch: .init(x: w-246, y: h-56)]
        for (id, v) in ctrls {
            v.center = hudS.pos[id.rawValue].map { CGPoint(x: CGFloat($0.x)*w, y: CGFloat($0.y)*h) } ?? (defs[id] ?? .zero)
            v.transform = .init(scaleX: CGFloat(hudS.scale), y: CGFloat(hudS.scale)); v.alpha = CGFloat(hudS.opacity)
            v.layer.borderColor = (editing ? UIColor(hex: 0x22C55E) : UIColor(white: 1, alpha: 0.32)).cgColor
        }
        crossV.subviews.forEach { $0.removeFromSuperview() }; crossV.isHidden = !hudS.showCross || aim
        let col = UIColor(hex: hudS.crossColor)
        if hudS.crossStyle == 1 { let d = UIView(frame: CGRect(x: 12, y: 12, width: 4, height: 4)); d.backgroundColor = col; d.layer.cornerRadius = 2; crossV.addSubview(d) }
        else if hudS.crossStyle == 2 { let c = UIView(frame: CGRect(x: 6, y: 6, width: 16, height: 16)); c.layer.borderWidth = 1.5; c.layer.borderColor = col.cgColor; c.layer.cornerRadius = 8; crossV.addSubview(c) }
        else { [CGRect(x: 13, y: 3, width: 2, height: 7), CGRect(x: 13, y: 18, width: 2, height: 7), CGRect(x: 3, y: 13, width: 7, height: 2), CGRect(x: 18, y: 13, width: 7, height: 2)].forEach { let l = UIView(frame: $0); l.backgroundColor = col; crossV.addSubview(l) } }
    }
    private func applyGfx() {
        scnView.contentScaleFactor = CGFloat(clampF(gfxS.scale, 0.75, Float(min(UIScreen.main.scale, 2.0))))
        scnView.antialiasingMode = gfxS.preset == 0 ? .none : .multisampling2X
        keyNode.light?.castsShadow = gfxS.shadows
        keyNode.light?.shadowMapSize = CGSize(width: gfxS.shadowSize, height: gfxS.shadowSize)
    }

    private func setupDrawer() {
        drawerV.frame = CGRect(x: view.bounds.width - 280, y: 52, width: 264, height: 290); drawerV.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
        drawerV.backgroundColor = UIColor(hex: 0x151D26, alpha: 0.96); drawerV.layer.cornerRadius = 10; drawerV.layer.borderWidth = 1; drawerV.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor; drawerV.isHidden = true; view.addSubview(drawerV)
        let seg = UISegmentedControl(items: ["เกม", "HUD", "กราฟิก"]); seg.selectedSegmentIndex = 0; seg.frame = CGRect(x: 10, y: 10, width: 244, height: 28)
        seg.addAction(UIAction { [weak self] _ in self?.dTab = seg.selectedSegmentIndex; self?.renderTab() }, for: .valueChanged); drawerV.addSubview(seg)
        dStack.axis = .vertical; dStack.spacing = 7; dStack.frame = CGRect(x: 10, y: 46, width: 244, height: 234); drawerV.addSubview(dStack)
    }
    private func renderTab() {
        dStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if dTab == 0 {
            let pSeg = UISegmentedControl(items: ["เดิน", "ยืน", "T-Pose"]); pSeg.selectedSegmentIndex = pose.rawValue
            pSeg.addAction(UIAction { [weak self] _ in self?.pose = BotPose(rawValue: pSeg.selectedSegmentIndex) ?? .patrol }, for: .valueChanged); dStack.addArrangedSubview(pSeg)
            let bRow = UIStackView(); bRow.spacing = 6; bRow.distribution = .fillEqually
            let m = mkBtn("บอท -"); m.addAction(UIAction { [weak self] _ in guard let s = self else { return }; s.loadout.bots = max(1, s.loadout.bots-1); s.spawnBots(s.loadout.bots); s.save() }, for: .touchUpInside)
            let p = mkBtn("บอท +"); p.addAction(UIAction { [weak self] _ in guard let s = self else { return }; s.loadout.bots = min(6, s.loadout.bots+1); s.spawnBots(s.loadout.bots); s.save() }, for: .touchUpInside)
            bRow.addArrangedSubview(m); bRow.addArrangedSubview(p); dStack.addArrangedSubview(bRow)
            let fl = mkBtn("กลับหน้าบอท (180°)"); fl.addAction(UIAction { [weak self] _ in self?.flip.toggle() }, for: .touchUpInside); dStack.addArrangedSubview(fl)
            let snd = mkBtn("เปิด/ปิดเสียง"); snd.addAction(UIAction { [weak self] _ in self?.sfx.enabled.toggle() }, for: .touchUpInside); dStack.addArrangedSubview(snd)
            let lb = mkBtn("กลับหน้า Lobby"); lb.backgroundColor = UIColor(hex: 0xB91C1C); lb.addAction(UIAction { [weak self] _ in self?.showPhase(0) }, for: .touchUpInside); dStack.addArrangedSubview(lb)
        } else if dTab == 1 {
            let mv = mkBtn("ย้ายตำแหน่งปุ่ม"); mv.backgroundColor = UIColor(hex: 0x16A34A); mv.addAction(UIAction { [weak self] _ in self?.editing = true; self?.doneBtn.isHidden = false; self?.drawerV.isHidden = true; self?.applyHud() }, for: .touchUpInside); dStack.addArrangedSubview(mv)
            let rs = mkBtn("รีเซ็ตตำแหน่งปุ่ม"); rs.addAction(UIAction { [weak self] _ in self?.hudS.pos.removeAll(); self?.applyHud(); self?.save() }, for: .touchUpInside); dStack.addArrangedSubview(rs)
            let cs = UISegmentedControl(items: ["กากบาท", "จุด", "วงกลม"]); cs.selectedSegmentIndex = hudS.crossStyle
            cs.addAction(UIAction { [weak self] _ in self?.hudS.crossStyle = cs.selectedSegmentIndex; self?.applyHud(); self?.save() }, for: .valueChanged); dStack.addArrangedSubview(cs)
            let sl = UISlider(); sl.minimumValue = 0.8; sl.maximumValue = 1.3; sl.value = hudS.scale; sl.addAction(UIAction { [weak self] _ in self?.hudS.scale = sl.value; self?.applyHud(); self?.save() }, for: .valueChanged); dStack.addArrangedSubview(sl)
            let op = UISlider(); op.minimumValue = 0.4; op.maximumValue = 1.0; op.value = hudS.opacity; op.addAction(UIAction { [weak self] _ in self?.hudS.opacity = op.value; self?.applyHud(); self?.save() }, for: .valueChanged); dStack.addArrangedSubview(op)
        } else {
            let g = UISegmentedControl(items: ["ต่ำ", "กลาง", "สูง"]); g.selectedSegmentIndex = gfxS.preset
            g.addAction(UIAction { [weak self] _ in guard let s = self else { return }; let k = g.selectedSegmentIndex; s.gfxS = GfxSettings(preset: k, scale: k == 0 ? 1 : (k == 1 ? 1.5 : 2), shadows: k > 0, shadowSize: k == 2 ? 2048 : (k == 1 ? 1024 : 512)); s.applyGfx(); s.save() }, for: .valueChanged); dStack.addArrangedSubview(g)
            let sh = mkBtn("เปิด/ปิดเงา"); sh.addAction(UIAction { [weak self] _ in self?.gfxS.shadows.toggle(); self?.applyGfx(); self?.save() }, for: .touchUpInside); dStack.addArrangedSubview(sh)
            let note = UILabel(); note.text = "ไม่มีรีเฉด / ไม่ปรับสีภาพ"; note.textColor = UIColor(white: 0.72, alpha: 1); note.font = .systemFont(ofSize: 12); note.textAlignment = .center; dStack.addArrangedSubview(note)
        }
    }
    private func mkBtn(_ title: String) -> UIButton {
        let b = UIButton(type: .system); b.setTitle(title, for: .normal); b.setTitleColor(.white, for: .normal)
        b.backgroundColor = UIColor(hex: 0x26313D); b.layer.cornerRadius = 6; b.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true; return b
    }
}
