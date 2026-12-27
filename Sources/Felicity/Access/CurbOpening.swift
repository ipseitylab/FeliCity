import Foundation
import simd

extension Lot {
    /// A two-to-three-metre apron cannot absorb a hillside. Regrade the
    /// pad against the nearest street station and leave the cut at its rear.
    func buildingGrade(_ terrain:Float,street:Float)->Float {
        guard wing?.approach==nil,road>0,kind != .offshoreBuoy,kind != .port else{return terrain+(foundationOffset ?? 0)}
        return clamp(terrain,street-0.43,street+0.31)+(foundationOffset ?? 0)
    }
    func buildingGrade(_ terrain:Land,on graph:StreetGraph)->Float {
        let ground=terrain.h(center)
        guard let i=graph.address(self) else{return ground+(foundationOffset ?? 0)}
        return buildingGrade(ground,street:graph.surveyY.indices.contains(i) ? graph.surveyY[i]:graph.nodes[i].xyz.y)
    }
}
struct CurbOpening:Sendable {
    let road:Int
    let center,axis:V2
    let half:Float
    func near(_ u:V2,_ at:Int,_ margin:Float)->Bool {
        guard at==road else{return false}
        let v=u-center
        return abs(dot(v,axis))<half+margin && abs(cross2(v,axis))<8
    }
}
extension EstateIndex {
    mutating func connect(_ lot:Lot,_ plan:DriveLayout) {
        if let path=lot.wing?.approach,path.count>=2 {
            let point=path[0].plane
            let opening=CurbOpening(road:lot.road,center:point,axis:perp(unit(path[1].plane-point)),half:3.48)
            let key=ParcelIndex.key(point)
            for i in -1...1 {for j in -1...1 {cuts[key+i+j*4096,default:[]].append(opening)}}
            return
        }
        let shift=perp(lot.tangent)*plan.d
        func add(_ x:Float,_ extent:Float) {
            let mouth=lot.center+shift+lot.tangent*x
            let p=CurbOpening(road:lot.road,center:mouth,axis:lot.tangent,half:extent)
            let r=V2(repeating:12)
            let a=(mouth-r)/48,b=(mouth+r)/48
            for y in Int(floor(a.y))...Int(floor(b.y)) {
                for x in Int(floor(a.x))...Int(floor(b.x)) {
                    cuts[x+y*4096,default:[]].append(p)
                }
            }
        }
        for gate in plan.gates {add(gate.x,gate.half)}
    }
    func entrance(_ p:V2,road:Int,margin:Float=1.16)->Bool {
        cuts[ParcelIndex.key(p)]?.contains{$0.near(p,road,margin)} ?? false
    }
}
