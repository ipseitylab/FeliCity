import Foundation
import simd
import FelicityContracts
import Metal

enum DetailLayout:String,CaseIterable {
    case detailSingle,detailLine,detailArc,detailRing
}
enum DetailPick:String,CaseIterable {
    case detailNearest,detailRadius,detailMarquee,detailSample
}
enum DetailAlignment:String,CaseIterable {
    case detailRelative,detailGround,detailPlane,detailSlope
}

/// Planted trees use the native conifer and broadleaf meshlets. A frozen age
/// holds the growth curve, independently of pollution and wildfire damage.
struct Cultivation:Codable,Sendable,Equatable {
    var evergreen:Bool
    var age:Int
    var day:Int
    var locked:Bool
    var immune:Bool

    var valid:Bool {(0...36500).contains(age) && (0...100_000_000).contains(day)}
    func age(on today:Int)->Int {min(36500,age+(locked ? 0:max(0,today-day)))}
    func rebased(to today:Int)->Self {
        var copy=self
        copy.age=age(on:today);copy.day=0
        return copy
    }
    func growth(on today:Int,exposure:Float)->V4 {
        let years=Float(age(on:today))/365
        let maturity=1-exp(-years/(evergreen ? 6:4))
        let stress=immune ? 0:min(0.78,max(0,exposure-0.05)*0.65)
        return V4(evergreen ? 1:2,(0.18+0.82*maturity)*(1-stress*0.28),stress,0)
    }
}

/// Geometry.dress appends authored trees and rocks before procedural plants.
/// Each in-flight slot owns its own copy of the hourly biological parameters.
final class CanopyFrame {
    let buffer:MTLBuffer
    private var hour:Int?,revision:UInt64?
    private(set) var count:UInt32=0
    init(_ device:MTLDevice)throws {
        guard let b=device.makeBuffer(length:Scenery.siteLimit*MemoryLayout<V4>.stride,options:.storageModeShared) else{throw Violation("capacity")}
        buffer=b
    }
    func update(_ city:City,revision:UInt64) {
        guard self.revision != revision || hour != city.town.hour else{return}
        hour=city.town.hour;self.revision=revision
        let dest=buffer.contents().assumingMemoryBound(to:V4.self)
        var n=0
        for item in city.decor.sites where item.kind == .tree || item.kind == .stone {
            guard n<Scenery.siteLimit else{break}
            if let tree=item.planting {
                let pollution=city.town.environment.local(item.point).pollution
                dest[n]=tree.growth(on:city.town.day,exposure:pollution.x+pollution.y*0.5)
            }else{dest[n]=V4(0,1,0,0)}
            n+=1
        }
        count=UInt32(n)
    }
}

struct DetailingOptions {
    var layout=DetailLayout.detailSingle
    var pick=DetailPick.detailNearest
    var permit:ManualPlacement?
    var filter:Detail?
    var buildings:BuildingGroup?
    var alignment=DetailAlignment.detailRelative
    var spacing:Float=8
    var jitter:Float=0
    var extent:Float=60
    var sweep:Float=90
    var treeDensity:Float=40
    var evergreens:Float=35
    var treeAge=10
    var lockAge=false,immune=false
    var mirror=false,repaint=false
    var selection=[Int:ObjectSite]()
    var mapStyle=MapStyle.mapTopography
    var wholeMap=false
    var exporting=false

    func plant(_ key:Int,day:Int)->Cultivation {
        Cultivation(evergreen:hashF(key &* 313 &+ 991)*100<evergreens,age:treeAge*365,day:day,locked:lockAge,immune:immune)
    }
    func forest(around center:V2,radius:Float,scale:Float,day:Int,seed:Int)->[ObjectSite] {
        let count=clamp(Int(Float.pi*radius*radius*treeDensity/10_000+0.5),1,900)
        return (0..<count).map{i in
            let j=i+seed*719
            let angle=Float(i)*2.3999632+hashF(j*79)*0.46
            let q=center+V2(cos(angle),sin(angle))*radius*sqrt((Float(i)+hashF(j*11))/Float(count))
            let planting=plant(j,day:day)
            let height=(planting.evergreen ? 8:6)+hashF(j*37)*6
            return ObjectSite(kind:.tree,point:q,size:height*scale,planting:planting)
        }
    }
    /// Open arrays start at the click. A ring is centered at the click and
    /// divides the circumference into equal arcs, with no duplicate endpoint.
    func array(_ base:ObjectSite,day:Int,seed:Int)throws->[ObjectSite] {
        let arc=sweep*Float.pi/180
        let length=layout == .detailRing ? extent*2*Float.pi:layout == .detailArc ? extent*arc:extent
        let ring=layout == .detailRing
        let count=layout == .detailSingle ? 1:ring ? max(3,Int(round(length/spacing))):1+Int(floor(length/spacing))
        guard count<=1024 else{throw Violation("capacity")}
        return (0..<count).map{i in
            var item=base
            let along=Float(i)*(ring ? length/Float(count):spacing)
            let start=V2(cos(base.yaw),sin(base.yaw))
            if layout == .detailLine {item.point+=start*along}
            if layout == .detailArc || ring {
                item.yaw+=along/extent
                let tangent=V2(cos(item.yaw),sin(item.yaw))
                item.point+=((ring ? V2.zero:perp(start))-perp(tangent))*extent
            }
            if layout != .detailSingle {
                let j=i+seed*211
                let offset=V2(hashF(j*31),hashF(j*17+4))*2-1
                item.point+=offset*(spacing*jitter*0.005)
            }
            if item.kind == .tree {item.planting=plant(seed+i,day:day)}
            return item
        }
    }
    func matches(_ site:ObjectSite)->Bool {filter == nil || site.kind==filter}
    func indices(_ locations:[V2],at p:V2,corner:V2?,radius:Float)->[Int] {
        switch pick {
        case .detailNearest,.detailSample:
            guard let i=locations.indices.min(by:{distance_squared(p,locations[$0])<distance_squared(p,locations[$1])}),
                  distance(p,locations[i])<=radius else{return []}
            return [i]
        case .detailRadius:return locations.indices.filter{distance(p,locations[$0])<=radius}
        case .detailMarquee:
            guard let a=corner else{return []}
            let minP=simd_min(p,a),maxP=simd_max(p,a)
            return locations.indices.filter{simd_reduce_min(locations[$0]-minP)>=0 && simd_reduce_min(maxP-locations[$0])>=0}
        }
    }
    func selected(_ sites:[ObjectSite],at p:V2,corner:V2?,radius:Float)->[Int:ObjectSite] {
        let candidates=sites.indices.filter{matches(sites[$0])}
        let keys=indices(candidates.map{sites[$0].point},at:p,corner:corner,radius:radius)
        return Dictionary(uniqueKeysWithValues:keys.map{let i=candidates[$0];return (i,sites[i])})
    }
    func stillSelected(in sites:[ObjectSite])->Bool {
        !selection.isEmpty && selection.allSatisfy{sites.indices.contains($0.key) && sites[$0.key]==$0.value}
    }
}

struct DetailTransform {
    let pivot:V2,translation:V2,yaw:Float,rise:Float,mirror:Bool,alignment:DetailAlignment
    let tint:Int?
    var axis:V2 {V2(cos(yaw),sin(yaw))}
    func rotated(_ vector:V2)->V2 {axis*(mirror ? -vector.x:vector.x)+perp(axis)*vector.y}
    func moved(_ point:V2)->V2 {pivot+translation+rotated(point-pivot)}
    func transformed(_ sites:[ObjectSite],land:Land)->[ObjectSite] {
        guard let origin=sites.min(by:{distance_squared(pivot,$0.point)<distance_squared(pivot,$1.point)}) else{return []}
        let plane=land.h(origin.point)+origin.height
        let reference=sites.map{moved($0.point)}
        // Project on the longest map axis for a stable slope, including
        // north-south selections. Relate the endpoints to their new terrain.
        let lo=reference.reduce(reference[0],simd_min),hi=reference.reduce(reference[0],simd_max)
        let k=(hi.x-lo.x)>(hi.y-lo.y) ? 0:1
        let a=reference.min{$0[k]<$1[k]}!,b=reference.max{$0[k]<$1[k]}!
        let from=land.h(a),to=land.h(b)
        return zip(sites,reference).map {site,p in
            var item=site
            item.point=p
            item.yaw=(yaw+(mirror ? Float.pi-site.yaw:site.yaw)).remainder(dividingBy:2*Float.pi)
            if mirror && site.kind == .customModel {item.flipped = !(site.flipped ?? false)}
            switch alignment {
            case .detailRelative:break
            case .detailGround:item.height=0
            case .detailPlane:item.height=plane-land.h(p)
            case .detailSlope:
                let t=(p[k]-a[k])/max(0.00001,b[k]-a[k])
                item.height=mixF(from,to,t)-land.h(p)
            }
            item.height+=rise
            if let tint,item.kind == .customModel || item.kind == .lamp {item.color=tint}
            return item
        }
    }
}
