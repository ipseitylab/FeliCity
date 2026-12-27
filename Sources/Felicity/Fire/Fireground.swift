import Foundation
import FelicityContracts
import simd

/// One record follows a fire from first call to regrowth. A dispatched
/// crew holds this id, never the id of a later fire on the same parcel.
struct FireSite:Codable,Equatable,Sendable,Identifiable {
    var id,lot,ignition:Int
    var point:V2
    var radius,heat,peak:Float
    var fuel:Float=1
    var moisture:Float=0
    var recovery:Float=0
    var treated:Float=0
    var extinguished:Int?
    var failed=false
    var burning:Bool {extinguished==nil}
    var forest:Bool {lot==0}
    var char:Float {
        let severity=clamp(0.12+peak*1.22,0,1)*(forest ? 1:0.87)
        return severity*(1-smooth(recovery))
    }
    var valid:Bool {
        (1...1_000_000_000).contains(id) && lot>=0 && (0...51_000_000).contains(ignition)
        && (extinguished.map{(ignition...51_000_000).contains($0)} ?? true)
        && abs(point.x)<WorldScale.half && abs(point.y)<WorldScale.half
        && (1...360).contains(radius) && heat<=peak && (0...1_000).contains(treated)
        && [heat,peak,fuel,moisture,recovery].allSatisfy{(0...1).contains($0)}
    }
    mutating func finish(hour:Int) {
        extinguished=max(ignition,hour)
        heat=0
    }
    mutating func apply(_ water:Float,hour:Int) {
        guard water>0 && burning else{return}
        treated+=water
        moisture=min(1,moisture+water*1.24)
        heat=max(0,heat-water)
        if heat<0.038 {finish(hour:hour)}
    }
}

struct Fireground:Codable,Equatable,Sendable {
    static let limit=1536
    static let simultaneous=128
    var sites=[FireSite]()
    var next=1,resolved=0,losses=0,treated=0
    var airborne=0
    var waterUsed:Double=0
    var valid:Bool {
        sites.count<=Self.limit && Set(sites.map(\.id)).count==sites.count
        && sites.allSatisfy{$0.valid && $0.id<next} && (1...1_000_000_001).contains(next)
        && [resolved,losses,treated,airborne].allSatisfy{(0...1_000_000_000_000).contains($0)} && (0...1e15).contains(waterUsed)
    }
    var active:Int {sites.reduce(0){$0+($1.burning ? 1:0)}}
    @discardableResult
    mutating func ignite(_ p:V2,lot:Int=0,radius:Float=19,heat:Float=0.24,hour:Int)->Int? {
        guard abs(p.x)<WorldScale.half,abs(p.y)<WorldScale.half,next<=1_000_000_000 else{return nil}
        if let k=sites.firstIndex(where:{$0.burning && $0.lot==lot && (lot>0 || distance_squared(p,$0.point)<225)}) {
            sites[k].heat=max(sites[k].heat,min(1,heat))
            sites[k].peak=max(sites[k].peak,sites[k].heat)
            return sites[k].id
        }
        if active>=Self.simultaneous {return nil}
        if sites.count==Self.limit {
            guard let k=sites.indices.filter({!sites[$0].burning}).max(by:{sites[$0].recovery<sites[$1].recovery}) else{return nil}
            sites.remove(at:k)
        }
        let level=clamp(heat,0.04,1)
        sites.append(FireSite(id:next,lot:lot,ignition:hour,point:p,radius:clamp(radius,1,360),heat:level,peak:level))
        next+=1
        return next-1
    }
    @discardableResult
    mutating func ignite(_ l:Lot,hour:Int,heat:Float)->Int? {
        ignite(l.center,lot:l.id,radius:length(l.footprint)*0.67,heat:heat,hour:hour)
    }
    mutating func wet(_ id:Int,dose:Float,litres:Float,flying:Bool,hour:Int) {
        guard let i=sites.firstIndex(where:{$0.id==id && $0.burning}) else{return}
        waterUsed+=Double(max(0,litres))
        if sites[i].treated==0 {treated+=1}
        sites[i].apply(dose,hour:hour)
        if !sites[i].burning {resolved+=1;if flying {airborne+=1}}
    }
}

extension Environment {
    var fireRisk:Float {
        let temperatureFactor=clamp((temperature-7)/31,0,1)
        let drought=clamp(Float(dryHours ?? 0)/218,0,1)
        let breeze=clamp(velocity/18,0,1)
        return clamp((0.14+temperatureFactor*0.41+drought*0.32+breeze*0.13)*(1-damp*0.73)*(1-snow)*(1-actualRain),0,1)
    }
    mutating func startWildfire(_ point:V2,radius:Float,hour:Int) {
        if fires==nil {fires=Fireground()}
        fires?.ignite(point,radius:clamp(radius*0.31,18,106),heat:0.49,hour:hour)
    }
}
