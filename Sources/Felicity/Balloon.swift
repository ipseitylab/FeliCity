import Foundation
import simd

/// Shared geometry in the same packed position/colour format as the other
/// vehicle meshes. Colour zero resolves to the operator's livery in Metal.
enum ScenicBalloon {
    static let offset = 44
    static let meshes = (0..<4).map(build) + [cable, passenger]

    static func build(_ level: Int) -> [V4] {
        let sides = [24,16,10,6][level]
        let profile: [V2] = [
            [0.92,3.15],[1.1,3.67],[1.72,4.49],[2.79,5.92],[4.31,7.81],
            [5.76,10.12],[6.37,12.23],[6.43,13.56],[6.07,15.63],
            [5.35,17.08],[4.22,18.28],[2.96,19.01],[1.43,19.38]
        ]
        let rings = [Array(profile.indices),[0,2,4,5,7,8,9,11,12],[0,4,6,8,10,12],[0,5,8,11]][level]
        var out = [V4]()
        func ring(_ a: Float, _ r: Float, _ h: Float) -> V3 { [r*cos(a),h,r*sin(a)] }
        func triangle(_ a: V3,_ b: V3,_ c: V3,_ rgb: Int) {
            out.append(V4(a,Float(rgb)));out.append(V4(b,Float(rgb)));out.append(V4(c,Float(rgb)))
        }
        func panel(_ a: V3,_ b: V3,_ c: V3,_ d: V3,_ rgb: Int) {
            triangle(a,b,c,rgb);triangle(a,c,d,rgb)
        }
        for j in 0..<sides {
            let a = Float(j)*Float.pi*2/Float(sides)
            let b = Float(j+1)*Float.pi*2/Float(sides)
            let color = j%4 == 0 ? 0xffdf82 : j%4 == 1 ? 0xfff3d7 : 0
            for (i,k) in zip(rings,rings.dropFirst()) {
                let p=profile[i],q=profile[k]
                let tint = i == 0 && level < 2 ? 0x814730 : (i==5 || i==9) ? 0x244d66 : color
                panel(ring(a,p.x,p.y),ring(a,q.x,q.y),ring(b,q.x,q.y),ring(b,p.x,p.y),tint)
            }
            let top = profile[rings.last!]
            triangle(ring(a,top.x,top.y),[0,19.55,0],ring(b,top.x,top.y),0xd14a2b)
        }
        for i in 0..<6 {
            let a=Float(i)*Float.pi/3,b=Float(i+1)*Float.pi/3
            panel(ring(a,0.81,0),ring(a,1.05,1.1),ring(b,1.05,1.1),ring(b,0.81,0),0xab7135)
            triangle(ring(a,0.81,0),ring(b,0.81,0),.zero,0x735235)
            if level < 3 {
                panel(ring(a-0.034,0.96,1.1),ring(a-0.024,0.92,3.15),
                      ring(a+0.024,0.92,3.15),ring(a+0.034,0.96,1.1),0x47443f)
                panel(ring(a,1.05,1.1),ring(a,1.05,1.22),ring(b,1.05,1.22),ring(b,1.05,1.1),0x604227)
            }
        }
        return out
    }

    /// Only the upper body rises above the gondola rim. Share a single
    /// small model, rotating each passenger toward their own view.
    static let passenger: [V4] = {
        var vertices = [V4]()
        func ring(_ j: Int, _ r: Float, _ h: Float) -> V3 {
            let a=Float(j)*Float.pi/4
            return V3(cos(a)*r,h,sin(a)*r)
        }
        let contour: [(Float,Float,Int)] = [
            (0.18,1.15,0),(0.191,1.38,0),(0.086,1.49,0),
            (0.11,1.56,0xdfa47e),(0.12,1.655,0xdfa47e),(0.104,1.73,0x422f25)
        ]
        for j in 0..<8 {
            for (from,to) in zip(contour,contour.dropFirst()) {
                let a=ring(j,from.0,from.1), b=ring(j+1,from.0,from.1)
                let c=ring(j+1,to.0,to.1), d=ring(j,to.0,to.1)
                let color = to.2==0xdfa47e && j>=4 ? 0x422f25 : to.2
                for v in [a,d,c,c,b,a] { vertices.append(V4(v,Float(color))) }
            }
            for v in [ring(j,0.104,1.73),V3(0,1.77,0),ring(j+1,0.104,1.73)] {
                vertices.append(V4(v,Float(0x422f25)))
            }
        }
        return vertices
    }()

    // Two crossed strips provide a thin winch cable from all viewpoints.
    static let cable: [V4] = {
        var out = [V4]()
        for p: V3 in [[0.026,0,0],[0,0,0.026]] {
            let h = V3(0,2,0)
            for v in [-p,p,p+h,p+h,h-p,-p] { out.append(V4(v,Float(0x4a4942))) }
        }
        return out
    }()

    static func height(at fraction: Float) -> Float {
        let ascent = smooth((fraction - 0.045) / 0.34)
        let descent = smooth((0.955 - fraction) / 0.34)
        return 76 * min(ascent, descent)
    }
}

extension City {
    func balloonPosition(_ receipt: ParkReceipt) -> V3? {
        guard receipt.kind == .balloonTrip, receipt.state == .rideRunning else { return nil }
        let site: Lot
        if town.lots.indices.contains(receipt.index), town.lots[receipt.index].id == receipt.site {
            site = town.lots[receipt.index]
        } else if let match = town.lots.first(where: { $0.id == receipt.site }) {
            site = match
        } else { return nil }
        guard let ride = site.parkRide, ride.kind == receipt.kind,
              ride.status(site,hour:town.hour,weather:town.environment) == .rideRunning else { return nil }
        let terrain = land.h(site.center)
        let path = plan.roads.first { $0.id == site.road }?.path ?? []
        let street = path.isEmpty ? terrain : path[clamp(site.index,0,path.count-1)].y
        let base = site.buildingGrade(terrain,street:street)
        return xyz(ride.anchors(site).pad,base+0.41+ScenicBalloon.height(at:calendar.fraction))
    }

    func drawBalloons(_ models: inout [[V4]], matrix: simd_float4x4) {
        guard let rides=town.market.rides else { return }
        for record in rides {
            guard let pos=balloonPosition(record) else { continue }
            let q=matrix*V4(pos+[0,10,0],1)
            guard q.w > -11, q.w < 7200, abs(q.x)<q.w+44, abs(q.y)<q.w+44 else { continue }
            let lod = q.w < 110 ? 0 : q.w < 330 ? 1 : q.w < 1040 ? 2 : 3
            let col = [0xd53f28,0x197692,0xec6734,0x277b63][record.site%4]
            let i = ScenicBalloon.offset + lod
            models[i].append(V4(pos,0)); models[i].append([1,Float(col),0,0])
            if lod <= 1 {
                for k in 0..<record.riders {
                    let a = Float(k)*Float.pi/4
                    let radial = V2(cos(a),sin(a))
                    let tint = [0xe47b32,0x27568a,0x238f6c,0xdfd4bc,0xa44236][(k+record.site)%5]
                    models[ScenicBalloon.offset+5].append(V4(pos+xyz(radial*0.62,0),radial.x))
                    models[ScenicBalloon.offset+5].append([radial.y,Float(tint),0,0])
                }
            }
            if lod == 0 {
                let h = ScenicBalloon.height(at:calendar.fraction)
                for j in 0..<Int(h/2) {
                    models[ScenicBalloon.offset+4].append(V4(pos-[0,Float(j+1)*2,0],0))
                    models[ScenicBalloon.offset+4].append([1,0,0,0])
                }
            }
        }
    }
}
