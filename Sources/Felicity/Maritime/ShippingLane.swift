import Foundation
import simd
import FelicityContracts

/// A fairway consists of a player's control points and certified tangential
/// fillets. Distances are horizontal arc lengths, independent of the tide.
struct ShippingLane:Codable,Sendable,Equatable {
    struct Crossing:Codable,Equatable,Sendable {
        let road:Int
        var start,finish:Float
        var roof:Float?
        func obstructs(_ route:ShippingLane,_ hull:SeaHull,_ land:Land)->Bool{
            guard let roof else{return true}
            let stage=land.surface(route.at((start+finish)*0.5))
            return stage+hull.mast+0.72>=roof
        }
    }
    let waypoints:[V2]
    private(set) var points=[V2]()
    private(set) var stations=[Float]()
    var depth:Float=0
    var clearance:Float=0
    var passages=[Crossing]()
    var fixed:[Crossing]?
    var blocked:MarineIssue?
    var length:Float {stations.last ?? 0}
    var valid:Bool{
        guard (1...64).contains(waypoints.count),(2...4096).contains(points.count),stations.count==points.count,
            stations.first==0,(1...100000).contains(length),passages.count<=192,
            (0...1000).contains(depth),(0...1000).contains(clearance),
            waypoints.allSatisfy(WorldScale.contains),points.allSatisfy(WorldScale.contains),
            let end=waypoints.last,distance_squared(end,points.last!)<0.01 else{return false}
        for i in 1..<points.count {
            guard stations[i]>stations[i-1],abs(stations[i]-stations[i-1]-distance(points[i-1],points[i]))<0.025 else{return false}
        }
        let all=passages+(fixed ?? [])
        return all.count<=192 && all.allSatisfy{$0.road>0 && $0.start>=0 && $0.finish>=$0.start && $0.finish<=length+0.1 && abs($0.roof ?? 0)<320}
    }
    init(start:V2,direction:V2,via:[V2],hull:SeaHull)throws {
        guard WorldScale.contains(start),(1...64).contains(via.count),via.allSatisfy(WorldScale.contains),
              abs(length_squared(direction)-1)<0.005 else{throw Violation("channelHint")}
        waypoints=via
        var route=[start]+via
        if dot(unit(via[0]-start),direction)<0.994 {
            let stem=clamp(distance(via[0],start)*0.33,hull.turn*1.24,hull.turn*2.28)
            route.insert(start+direction*stem,at:1)
        }
        points=[start];stations=[0]
        var reserved:Float=0
        for i in 1..<route.count {
            let p=route[i],front=unit(p-route[i-1])
            let distanceIn=distance(p,route[i-1])
            guard distanceIn>reserved+1.5 else{throw Violation("channelTurn")}
            if i==route.count-1 {append(p);break}
            let outgoing=unit(route[i+1]-p)
            let theta=atan2(cross2(front,outgoing),dot(front,outgoing))
            if abs(theta)<0.025 {append(p);reserved=0;continue}
            guard abs(theta)<2.64 else{throw Violation("channelTurn")}
            let tangent=tan(abs(theta)*0.5)
            let room=min(distanceIn-reserved,distance(p,route[i+1])*0.68)
            let radius=min(hull.turn*2.2,(room-0.82)/tangent)
            guard radius>=hull.turn else{throw Violation("channelTurn")}
            reserved=radius*tangent
            let a=p-front*reserved
            let center=a+perp(front)*(theta>0 ? radius:-radius)
            append(a)
            let n=max(3,Int(ceil(abs(theta)/0.082)))
            for k in 1...n {
                let u=theta*Float(k)/Float(n)
                let offset=a-center
                append(center+offset*cos(u)+perp(offset)*sin(u))
            }
        }
        guard length>max(55,hull.length*1.68),valid else{throw Violation("channelHint")}
    }
    private mutating func append(_ p:V2){
        let step=distance(points.last!,p)
        if step<0.02 {return}
        stations.append(length+step);points.append(p)
    }
    func leg(_ s:Float)->Int{
        var lo=0,hi=stations.count-1
        while lo+1<hi {
            let m=(lo+hi)/2
            if stations[m]<s {lo=m}else{hi=m}
        }
        return lo
    }
    func at(_ s:Float)->V2{
        let i=leg(s)
        let u=clamp((s-stations[i])/(stations[i+1]-stations[i]),0,1)
        return lerp(points[i],points[i+1],u)
    }
    func heading(_ s:Float)->V2{unit(at(s+2.6)-at(s-2.6))}
    static func water(_ p:V2,_ land:Land)->Float {
        guard WorldScale.contains(p) else{return 0}
        let q=land.fluid(p)
        if q.x<=0 {return 0}
        if !RegionalGrid.inCore(p) {return q.x}
        return min(q.x,max(0,land.bed[Land.index(p)]+q.x-land.h(p)))
    }
    static func sounding(_ p:V2,_ dir:V2,hull:SeaHull,land:Land)->Float{
        let edge=perp(dir)*(hull.beam*0.5+0.68)
        return min(water(p,land),water(p+edge,land),water(p-edge,land))
    }
    mutating func survey(_ hull:SeaHull,land:Land,net:Network,harbor:Harbor,berth:Int)throws{
        passages=[];fixed=nil;depth=999;clearance=999;blocked=nil
        let beam=hull.beam*0.5+0.72
        let components=harbor.parts.filter{$0.id != berth}.map(\.plot)
        for i in 1..<points.count {
            let a=points[i-1],b=points[i]
            if components.contains(where:{$0.touches(a,b,margin:beam)}) {throw Violation("channelBlocked")}
        }
        var piles=[Int:[(p:V2,r:Float)]]()
        for pier in net.piers {
            if let b=harbor.span(pier.road),abs(dot(pier.top.plane-b.center.plane,b.axis))<=b.radius+1.9 {continue}
            piles[Network.key(pier.top.plane),default:[]].append((pier.top.plane,pier.radius))
        }
        // Both end manoeuvres include a slow turn between headway and
        // sternway. Test the whole swept disc rather than the centre alone.
        for p in [points.first!,points.last!] {
            let r=hull.length*0.52
            for ring in 1...max(1,Int(ceil(r/4))) {
                let radius=min(r,Float(ring)*4)
                let n=max(12,Int(ceil(radius*1.6)))
                for j in 0..<n {
                    let t=Float(j)*2*Float.pi/Float(n)
                    let q=p+V2(cos(t),sin(t))*radius
                    depth=min(depth,Self.water(q,land))
                    if depth<hull.minimumDepth {throw Violation("shallowChannel")}
                    if components.contains(where:{$0.contains(q,extra:0.6)}) || net.occupied(q) {throw Violation("channelSpace")}
                }
            }
        }
        let count=Int(ceil(length/3.25))
        var encountered=[Int:Int]()
        var bridges=[Crossing]()
        for j in 0...count {
            let s=length*Float(j)/Float(count),p=at(s),dir=heading(s)
            depth=min(depth,Self.sounding(p,dir,hull:hull,land:land))
            if depth<hull.minimumDepth {throw Violation("shallowChannel")}
            let key=Network.key(p)
            if !piles.isEmpty {
                for z in -1...1 {for x in -1...1 {
                    if let list=piles[key+z*2048+x],list.contains(where:{distance($0.p,p)<beam+$0.r}) {throw Violation("channelPier")}
                }}
            }
            var obstructed=false
            net.around(p){edge in
                let run=(edge.b-edge.a).plane
                let u=clamp(dot(p-edge.a.plane,run)/max(0.0001,length_squared(run)),0,1)
                let hit=lerp(edge.a,edge.b,u)
                if distance(hit.plane,p)>edge.half+beam {return}
                let surface=land.surface(p)
                if hit.y<surface-hull.draft-2 {return}
                let gap=hit.y-surface-net.soffit(edge.road,edge.i)
                clearance=min(clearance,max(0,gap))
                if gap<=hull.mast+0.72 {
                    guard let bridge=harbor.span(edge.road) else{obstructed=true;return}
                    let k=cross2(dir,bridge.axis)
                    guard abs(k)>0.45 else{obstructed=true;return}
                    let q=p+dir*(cross2(bridge.center.plane-p,bridge.axis)/k)
                    guard bridge.admits(q,heading:dir,hull:hull,water:surface) else{obstructed=true;return}
                }
                let roof=gap+surface
                if let i=encountered[edge.road],s-bridges[i].finish<8 {
                    bridges[i].finish=s;bridges[i].roof=min(bridges[i].roof ?? roof,roof)
                }else{
                    encountered[edge.road]=bridges.count
                    bridges.append(Crossing(road:edge.road,start:s,finish:s,roof:roof))
                }
            }
            if obstructed {throw Violation("channelBridge")}
            if bridges.count>192 {throw Violation("capacity")}
        }
        var clear=[Crossing]()
        for b in bridges {
            if b.obstructs(self,hull,land),harbor.span(b.road) != nil {passages.append(b)}
            else{clear.append(b)}
        }
        fixed=clear.isEmpty ? nil:clear
    }
}
