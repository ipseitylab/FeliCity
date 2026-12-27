import Foundation
import simd
import FelicityContracts

struct RapidPlatform:Sendable {
    let raised,left:Bool
    let width,reach:Float
    var landing:Float?
    var shared=false
    var overpass=false
    var exitAt:Float {overpass || !raised ? 16.5:10.72}
    var moduleScale:Float {clamp((shared ? width*0.5:width)/3.22,0.45,1)}
}
extension Section {
    /// A median surface transitway with local carriageways, or a stand-alone
    /// two-way deck. Both use the same ordered, editable strip model.
    static func busRapidTransit(elevated:Bool)->Self {
        var result=Section.preset(.avenue)
        result.median=false;result.walk=false;result.trees=false;result.lamps=true
        result.stacking = .viaduct;result.crossDesign = .crossStraight
        result.elevation=elevated ? 10.5:0
        result.profile=elevated ? .bridge:.automatic
        var left=[Strip]()
        if !elevated {
            left=[Strip(.sidewalk,width:2.85),Strip(.green,width:1.32),
                  Strip(.drive,direction:-1),Strip(.drive,direction:-1)]
        }
        left += [Strip(.brtPlatform,direction:-1),Strip(.brtLane,direction:-1)]
        result.parts=left+[Strip(.shoulder,width:0.73)]+left.reversed().map{Strip($0.kind,width:$0.width)}
        result.lanes=result.count
        for i in 0..<result.count where result.role(i) == .brtLane {
            result.configure(i,LaneControl(limit:elevated ? 80:60))
        }
        return result
    }
    var hasBRT:Bool {parts?.contains{$0.kind == .brtLane} == true}
    struct Berth {
        var index:Int
        var left:Bool
        var platform:StripRange
    }
    /// Require immediate adjacency. Never board through an intervening
    /// traffic lane, median, cycle path, guardrail or column reservation.
    func brtBerth(_ direction:Int)->Berth? {
        let strips=layout
        var candidate:Berth?
        for i in strips.indices where strips[i].strip.kind == .brtLane && strips[i].strip.direction==direction {
            for sign in [direction,-direction] {
                let next=i+sign
                guard strips.indices.contains(next),strips[next].strip.kind == .brtPlatform else{continue}
                let berth=Berth(index:strips.prefix(i).filter{$0.strip.kind.active}.count,left:sign != direction,platform:strips[next])
                if !berth.left {return berth}
                candidate=berth
            }
        }
        return candidate
    }
    var palette:[StripKind] {
        StripKind.allCases.filter{
            kind == .rail ? (!$0.active || $0 == .railTrack) && $0 != .brtPlatform:$0 != .railTrack
        }
    }
}
extension Line {
    mutating func applyRapidDefaults(_ settings:inout LineFleet) {
        guard mode == .brt else{return}
        fare=200;paint=0x147f80;vehicles=6
        settings.dwell=22;settings.headway=300
    }
}
