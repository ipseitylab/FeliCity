import Foundation
import simd

struct BuiltPlot:Sendable {
    let outline:Plot,lot:Int,front:Int,base:Float
    var drive:DriveLayout?
}
struct EstateIndex:Sendable {
    var buildings=[BuiltPlot]()
    var footways=[Int:[Plot]]()
    var cuts=[Int:[CurbOpening]]()
    var byCell=[Int:[Int]]()
    mutating func add(_ site:BuiltPlot){
        let p=site.outline
        let size=abs(p.x)*p.half.x+abs(p.z)*p.half.y+V2(repeating:6.1)
        let lo=(p.center-size)/48,hi=(p.center+size)/48
        for j in Int(floor(lo.y))...Int(floor(hi.y)){
            for i in Int(floor(lo.x))...Int(floor(hi.x)){
                byCell[i+4096*j,default:[]].append(buildings.count)
            }
        }
        buildings.append(site)
    }
    mutating func clearPath(_ plot:Plot) {
        let r=V2(repeating:length(plot.half)+4)
        let lo=(plot.center-r)/48,hi=(plot.center+r)/48
        for j in Int(floor(lo.y))...Int(floor(hi.y)){
            for i in Int(floor(lo.x))...Int(floor(hi.x)){footways[i+4096*j,default:[]].append(plot)}
        }
    }
    func accessOnly(_ p:V2,_ d:Float)->Bool {
        footways[ParcelIndex.key(p)]?.contains{$0.contains(p,extra:d)} ?? false
    }
    func close(_ p:V2,within d:Float)->Bool {
        if accessOnly(p,d){return true}
        guard let list=byCell[ParcelIndex.key(p)] else{return false}
        return list.contains{buildings[$0].outline.contains(p,extra:d)}
    }
    // A four-metre terrain cell can straddle both a cut or fill and a lot.
    // Leave a clear bed under the slab without ever raising an adjacent road.
    func seat(_ field:inout GroundSurface,land:Land) {
        for site in buildings {
            let p=site.outline,r=length(p.half)+7
            func cut(_ q:V2,_ h:Float)->Float {
                if h<site.base-0.04 {return h}
                let u=p.distanceToBoundary(q)
                let w=smooth((u-3.63)*0.31)
                return mixF(site.base-0.04,h,w)
            }
            field.region.edit(p.center,p.center,r,core:land.bed,cut)
            Land.box(p.center,p.center,r){i,q in field[i]=cut(q,field[i])}
        }
    }
}
extension Geometry {
    /// An apron projects to the fitted kerb, following the actual road profile
    /// at each station. Skirts protect a foundation on a sloped or cut site.
    mutating func access(_ net:Network,_ plan:Plan) {
        guard !cache.estates.buildings.isEmpty else{return}
        let lookup=Dictionary(plan.roads.map{($0.id,$0.section)},uniquingKeysWith:{a,_ in a})
        for site in cache.estates.buildings where site.lot>0 {
            let p=site.outline,base=site.base+0.16
            let ring=p.corners
            for i in ring.indices {
                let a=ring[i],b=ring[(i+1)%4]
                let lower=min(base-0.677,floor.height(a)-0.632,floor.height(b)-0.632,
                              floor.height((a+b)*0.5)-0.632)
                quad(xyz(a,base-0.017),xyz(b,base-0.017),xyz(b,lower),xyz(a,lower),0x8a8880)
            }
            guard let s=lookup[site.front] else{continue}
            let center=p.center+p.z*p.half.y
            let gates=site.drive?.gates ?? []
            let span=gates.map{abs($0.x)+$0.half}.max() ?? 0
            let extent=min(p.half.x-0.091,max(22.4,span+0.42))
            let n=max(3,Int(ceil(extent*0.715)))
            var samples=(0...n).map{mixF(-extent,extent,Float($0)/Float(n))}
            for gate in gates {
                for sign:Float in [-1,1] {
                    let x=gate.x+sign*gate.half
                    if x > -extent+0.03 && x<extent-0.03 {
                        samples.removeAll{abs($0-x)<0.05};samples.append(x)
                    }
                }
            }
            samples.sort()
            var last:(V3,V3)?
            for (i,x) in samples.enumerated() {
                let u=0.5+x/(extent*2)
                let street=center+p.x*x
                var best:V3?,gap:Float=9,walk=s.walk
                net.around(street){seg in
                    guard seg.road==site.front else{return}
                    let along=(seg.b-seg.a).plane,span=length_squared(along)
                    if span<0.0001 {return}
                    let side=perp(unit(along))
                    let x=dot(p.z,side)>=0 ? side:-side
                    if dot(p.z,x)<0.57 {return}
                    let kerb=seg.a.plane-x*seg.half
                    let t=clamp(dot(street-kerb,along)/span,0,1)
                    let q=lerp(seg.a,seg.b,t)-xyz(x*(seg.half-0.047),0)
                    let d=distance(q.plane,street)
                    if d>=gap || dot(q.plane-street,p.z)<0 {return}
                    best=q;gap=d;walk=s.sidewalk(dot(p.z,side)>=0 ? -1:1)>0
                }
                guard let guide=best else{last=nil;continue}
                let apron=gates.contains{abs(x-$0.x)<$0.half+0.025}
                let a=xyz(street,base+(apron ? 0.105:-0.008))
                let b=guide+V3(0,walk ? 0.179:0.047,0)
                if let (c,d)=last {
                    let mid=(x+samples[i-1])/2
                    let tone=gates.contains{abs(mid-$0.x)<$0.half} ? PavementFinish.coating(Strip(.drive),0x555653):
                        PavementFinish.coating(Strip(.sidewalk),abs(u-0.5)<0.163 ? 0xb2b0a3:0xbebcb0)
                    quad(c,d,b,a,tone)
                    if abs(a.y-b.y)>0.661 {
                        quad(a,b,b-[0,0.657,0],a-[0,0.657,0],0x92918c)
                    }
                }else{quad(a,b,b-[0,1.93,0],a-[0,1.93,0],0x92918c)}
                if i==samples.count-1{quad(a,b,b-[0,1.93,0],a-[0,1.93,0],0x92918c)}
                last=(a,b)
            }
        }
    }
}
