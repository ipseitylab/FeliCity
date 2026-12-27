import Foundation
import simd

/// The surveyed vertices are deliberately kept in Plan. The same physical
/// alignments are indexed by the picker, road graph, simulation and mesher.
/// Sample indices never change, since existing addresses may refer to them.
struct RoadDesign: Sendable {
    var paths=[Int:[V3]]()
    var directions=[ArmID:V2]()   // physical outward tangent
    var setbacks=[ArmID:Float]()
    var repairs=Set<Int>()
    var constrained=Set<Int>()

    private struct Leg {
        let index:Int, key:ArmID, point:V3, axis:V2
        let meters:Float
        init(_ road:Road,_ index:Int,_ sign:Int) {
            self.index=index;key=ArmID(road:road.id,along:sign)
            let p=road.path,k=sign>0 ? 0:p.count-1
            point=p[k];axis=unit(p[k+sign].plane-p[k].plane)
            var total:Float=0
            for i in 1..<p.count { total+=distance(p[i-1].plane,p[i].plane) }
            meters=total
        }
    }
    private struct Bend {
        let a,b:Leg
        let half:Float
        let point:V3
        let delta:Float
        var reach:Float
        let minimum:Float
        var available:Float
        var blocked=false
        init(_ a:Leg,_ b:Leg,_ roads:[Road]) {
            self.a=a;self.b=b
            let x=roads[a.index].section,y=roads[b.index].section
            half=max(x.half,y.half)
            point=a.point+(b.point-a.point)*0.5
            delta=atan2(cross2(-a.axis,b.axis),-dot(a.axis,b.axis))
            let factor=tan(min(1.49,abs(delta)*0.5))
            let inner=max(x.corners ?? 0,y.corners ?? 0)
            let desired=max(half+max(4.2,inner),half*1.65+4.5)
            let rate:Float = (x.kind == .freeway || y.kind == .freeway) ? 1.6:1
            reach=min(115,max(min(12,half*0.7),desired*rate*factor))
            minimum=(half+2.75)*factor*1.045
            available=min(a.meters,b.meters)*0.985
        }
    }
    private static func key(_ p:V2)->Int {
        Int((p.x*64).rounded())+Int((p.y*64).rounded())*4_194_304
    }
    /// Resolve a short, exactly retraced tail found in early saves. Keep both
    /// IDs and their station counts, and the actual point of departure. Only
    /// the derived alignment changes. An attached branch or a grade-separated
    /// crossing must never move onto the returning leg.
    private static func continuousTail(_ trunk:Road,_ back:Road)->([V3],[V3])?{
        let a=trunk.path,b=back.path
        guard trunk.section==back.section,trunk.orders==nil,back.orders==nil,
              distance(a.last!.plane,b[0].plane)<0.026,abs(a.last!.y-b[0].y)<0.23 else{return nil}
        let heave=b.last!.plane-b[0].plane,len=length(heave)
        guard len>0.8,len<max(14,back.section.half*2.4) else{return nil}
        let axis=heave/len
        var d:Float=0
        for v in b {
            let q=v.plane-b[0].plane
            guard abs(cross2(q,axis))<0.024,dot(q,axis)+0.001>=d else{return nil}
            d=dot(q,axis)
        }
        var start=a.count-1
        let reach=min(Float(b.count-1)*7.2,max(12,back.section.half*1.9))
        while start>0 {
            let q=a[start-1].plane-b[0].plane
            guard abs(cross2(q,axis))<0.024,dot(q,axis)>0 else{break}
            start-=1
            if dot(q,axis)>=len+reach*1.42 {break}
        }
        let clear=dot(a[start].plane-b.last!.plane,axis)
        guard clear>max(5,reach*0.75),start<a.count-2 else{return nil}
        func at(_ distance:Float)->V3 {
            let x=b[0].plane+axis*distance
            for i in (start+1..<a.count).reversed(){
                let e=a[i-1].plane-a[i].plane
                let t=dot(x-a[i].plane,e)/max(1e-6,length_squared(e))
                if t<=1.0002 {return xyz(x,mixF(a[i].y,a[i-1].y,clamp(t,0,1)))}
            }
            return xyz(x,a[start].y)
        }
        guard b.allSatisfy({abs($0.y-at(dot($0.plane-b[0].plane,axis)).y)<0.23}) else{return nil}
        var first=a,second=b
        let splice=min(reach,clear*0.78)
        for i in start+1..<a.count {
            let t=Float(i-start)/Float(a.count-1-start)
            first[i]=at(len+mixF(clear,splice,t))
        }
        for i in b.indices {second[i]=at(len+splice*(1-Float(i)/Float(b.count-1)))}
        second[0]=first.last!;second[b.count-1]=b.last!
        return (first,second)
    }

    init(){}
    init(_ plan:Plan){
        var roads=plan.roads
        var ends=[Int:[Leg]]()
        var starts=Set<Int>()
        for i in roads.indices {
            let r=roads[i]
            guard !r.ring,r.section.kind != .slip else{continue}
            starts.insert(Self.key(r.path[0].plane))
        }
        var previous=[Int:Int]()
        for i in roads.indices {
            let r=roads[i]
            if r.ring || r.section.kind == .slip {continue}
            let start=Self.key(r.path[0].plane),end=Self.key(r.path.last!.plane)
            if let j=previous[start],starts.contains(end),
               let (first,second)=Self.continuousTail(roads[j],r) {
                roads[j].path=first;roads[i].path=second
                paths[roads[j].id]=first;paths[r.id]=second
                repairs.insert(roads[j].id);repairs.insert(r.id)
                previous[start]=nil
            }
            previous[end]=i
        }
        for i in roads.indices where !roads[i].ring && roads[i].section.kind != .slip {
            for sign in [1,-1] {
                let leg=Leg(roads[i],i,sign)
                ends[Self.key(leg.point.plane),default:[]].append(leg)
            }
        }
        var bends=[Bend](),owners=[ArmID:Int]()
        for k in ends.keys.sorted(){
            guard let pair=ends[k],pair.count==2 else{continue}
            let a=pair[0],b=pair[1]
            guard a.index != b.index,abs(a.point.y-b.point.y)<=1.5,
                  distance(a.point.plane,b.point.plane)<0.02 else{continue}
            let turn=Bend(a,b,roads)
            if abs(turn.delta)>2.94 {constrained.insert(a.key.road);constrained.insert(b.key.road);continue}
            owners[a.key]=bends.count;owners[b.key]=bends.count
            bends.append(turn)
        }
        if bends.isEmpty {return}
        // Find intervening crossings before rounding a corner. A third road
        // through the survey vertex owns that vertex and suppresses the bend.
        var nearby=[Int:[Int]]()
        for (i,b) in bends.enumerated() {
            let k=Network.key(b.point.plane),r=Int(ceil((min(b.available,b.reach)+16)/32))
            for z in -r...r {for x in -r...r {nearby[k+x+z*2048,default:[]].append(i)}}
        }
        for road in roads {
            let p=road.path
            for j in 1..<p.count {
                let a=p[j-1],v=p[j]-a
                guard let hits=nearby[Network.key(a.plane+v.plane*0.5)] else{continue}
                for i in hits {
                    let b=bends[i]
                    if b.blocked || b.a.key.road==road.id || b.b.key.road==road.id {continue}
                    let w=b.point.plane-a.plane
                    let h=clamp(dot(w,v.plane)/max(1e-6,length_squared(v.plane)),0,1)
                    if length_squared(w-v.plane*h)<0.0009 && abs(a.y+v.y*h-b.point.y)<=1.5 {
                        bends[i].blocked=true;continue
                    }
                    for leg in [b.a,b.b] {
                        let det=cross2(v.plane,leg.axis)
                        if abs(det)<0.00001 {continue}
                        let t=cross2(w,leg.axis)/det,d=cross2(w,v.plane)/det
                        if t >= -0.001,t<=1.001,d>0.03,d<b.available,abs(a.y+v.y*t-b.point.y)<3.6 {
                            bends[i].available=min(bends[i].available,max(0.05,d-1.2))
                        }
                    }
                }
            }
        }
        // Adjacent bends compete for *length*, not a fixed 50/50 cut. Share
        // spare length in proportion to the minimum viable inside radius.
        for i in bends.indices {
            bends[i].reach=bends[i].blocked ? 0:min(bends[i].reach,bends[i].available)
            let angle=abs(bends[i].delta)
            if angle<0.004 {bends[i].reach=0;continue}
            if angle<0.32 {
                // An already sampled arc has adjacent secants which turn
                // together. Do not round it again after a branch is placed.
                let b=bends[i]
                func tangentChange(_ leg:Leg)->Float {
                    let p=roads[leg.index].path
                    if p.count<3 {return 0}
                    let v=leg.key.along>0 ? p[2]-p[1]:p[p.count-3]-p[p.count-2]
                    return acos(clamp(dot(unit(v.plane),leg.axis),-1,1))
                }
                if tangentChange(b.a)+tangentChange(b.b)>angle*0.6 {bends[i].reach=0}
            }
        }
        for r in roads {
            guard let x=owners[ArmID(road:r.id,along:1)],let y=owners[ArmID(road:r.id,along:-1)],x != y else{continue}
            let a=bends[x],b=bends[y]
            let usable:Float=(a.a.key.road==r.id ? a.a.meters:a.b.meters)*0.995
            if a.reach+b.reach<=usable {continue}
            let ma=min(a.reach,a.minimum),mb=min(b.reach,b.minimum)
            if ma+mb>=usable {
                let k=usable/max(ma+mb,0.00001)
                bends[x].reach=ma*k;bends[y].reach=mb*k
            }else{
                let t=(usable-ma-mb)/max(a.reach-ma+b.reach-mb,0.00001)
                bends[x].reach=ma+(a.reach-ma)*t;bends[y].reach=mb+(b.reach-mb)*t
            }
        }
        for b in bends where !b.blocked {
            let forward=unit(b.b.axis-b.a.axis)
            directions[b.a.key] = -forward;directions[b.b.key]=forward
            if b.reach>0 && b.reach<b.half*tan(abs(b.delta)*0.5)*1.075 {
                constrained.insert(b.a.key.road);constrained.insert(b.b.key.road)
            }
            if b.reach<0.025 {continue}
            let curve=SpiralArc(entry:-b.a.axis,exit:b.b.axis,angle:b.delta,setback:b.reach,half:b.half)
            let midpoint=b.point.plane+curve.point(0.5)
            for leg in [b.a,b.b] {
                let r=roads[leg.index],p=r.path,dir=leg.key.along
                var result=paths[r.id] ?? p
                let first=dir>0 ? 0:p.count-1
                result[first]=xyz(midpoint,b.point.y)
                var station:Float=0
                for k in 1..<p.count {
                    let i=first+k*dir
                    station+=distance(p[i].plane,p[i-dir].plane)
                    if station>=b.reach {break}
                    let t=station/b.reach
                    let u=leg.key==b.a.key ? (1-t)*0.5:(1+t)*0.5
                    let residual=p[i].plane-(leg.point.plane+leg.axis*station)
                    let adjusted=b.point.plane+curve.point(u)+residual
                    result[i]=xyz(adjusted,p[i].y)
                }
                paths[r.id]=result;setbacks[leg.key]=b.reach
            }
        }
    }
    func alignment(_ road:Road)->[V3]{paths[road.id] ?? road.path}
    func roads(in plan:Plan)->[Road] {
        if paths.isEmpty {return plan.roads}
        var result=plan.roads
        for i in result.indices {
            if let p=paths[result[i].id] {result[i].path=p}
        }
        return result
    }
}

/// Tangent integration in a local frame keeps millimetre errors independent of
/// map coordinates. A short linear curvature ramp at each tangent leads into
/// the circular part. On constrained corners the ramp is shortened first.
private struct SpiralArc {
    let table:[V2]
    init(entry:V2,exit:V2,angle:Float,setback:Float,half:Float) {
        let radius=setback/max(0.00001,tan(abs(angle)*0.5))
        let spiral=clamp((radius-half)/max(radius,0.01)*0.20,0.005,0.16)
        let count=128
        let dt=1/Float(count)
        var p=V2.zero,samples=[p]
        samples.reserveCapacity(count+1)
        for i in 0..<count {
            let s=(Float(i)+0.5)*dt
            let u=min(s,1-s)
            let turn=(u<spiral ? 0.5*u*u/spiral:u-0.5*spiral)/(1-spiral)
            let a=angle*(s<0.5 ? turn:1-turn)
            p+=(entry*cos(a)+perp(entry)*sin(a))*dt
            samples.append(p)
        }
        let arc=length(entry+exit)*setback/max(length(p),0.00001)
        for i in samples.indices {samples[i]=samples[i]*arc-entry*setback}
        samples[count]=exit*setback
        table=samples
    }
    func point(_ t:Float)->V2 {
        let position=clamp(t,0,1)*Float(table.count-1)
        let i=min(table.count-2,Int(position))
        return lerp(table[i],table[i+1],position-Float(i))
    }
}
extension Network {
    /// Return a geometric pick only inside the swept corridor. Intended for
    /// wide custom sections where picking a kerb is a normal user gesture.
    func pickRoad(_ p:V2,margin:Float=4)->Hit? {
        guard let hit=nearest(p,limit:48+margin) else{return nil}
        let k=Self.key(hit.point.plane)
        for z in -1...1 {for x in -1...1 {
            guard let items=cells[k+x+z*2048],let s=items.first(where:{$0.road==hit.road && $0.i==hit.i}) else{continue}
            return hit.dist<s.half+margin ? hit:nil
        }}
        return nil
    }

    /// Detect drawing along an occupied axis. Collinear extensions which only
    /// meet at the endpoint and physically separate decks remain legal.
    func retraces(_ p:V2,_ q:V2,elevation:Float,roads:[Road]=[])->Bool{
        let delta=q-p,len=length(delta)
        if len<1 {return false}
        let u=delta/len
        let probe=min(3,len*0.32)
        for a in [p+u*probe,q-u*probe] {
            var overlap=false
            around(a){s in
                let v=(s.b-s.a).plane
                guard !overlap,abs(dot(unit(v),u))>0.9999 else{return}
                let t=clamp(dot(a-s.a.plane,v)/max(1e-5,length_squared(v)),0,1)
                guard distance(a,s.a.plane+v*t)<0.14 else{return}
                let level=roads.first(where:{$0.id==s.road})?.section.elevation ?? 0
                overlap=abs(level-elevation)<1.51
            }
            if overlap{return true}
        }
        return false
    }

    /// When branching from a rounded portion, preserve the visible geometry
    /// as explicit survey samples. Only connected bends require baking. A
    /// straight extension retains its original, editable control vertex.
    func adoptCurves(_ points:[V2],in plan:inout Plan){
        guard !design.paths.isEmpty else{return}
        var take=Set<Int>()
        for point in points {
            guard let hit=nearest(point,limit:0.05),let physical=design.paths[hit.road],
                  let r=plan.roads.first(where:{$0.id==hit.road}),r.path.indices.contains(hit.i+1) else{continue}
            if distance_squared(physical[hit.i].plane,r.path[hit.i].plane)>1e-6 ||
               distance_squared(physical[hit.i+1].plane,r.path[hit.i+1].plane)>1e-6 {take.insert(r.id)}
        }
        var stack=Array(take)
        while let id=stack.popLast() {
            for j in byRoad[id] ?? [] where junctions[j].continuous {
                for leg in junctions[j].arms where design.paths[leg.road] != nil {
                    if take.insert(leg.road).inserted {stack.append(leg.road)}
                }
            }
        }
        if take.isEmpty {return}
        for i in plan.roads.indices where take.contains(plan.roads[i].id) {
            if let p=design.paths[plan.roads[i].id] {plan.roads[i].path=p}
        }
    }
}

extension Plan {
    func cost(from old:Plan,network:Network)->Int64 {
        if network.design.paths.isEmpty {return cost(from:old)}
        // Freezing an existing bend into survey coordinates adds no asphalt.
        var reference=old
        let current=Dictionary(uniqueKeysWithValues:roads.map{($0.id,$0)})
        for k in reference.roads.indices {
            let id=reference.roads[k].id
            if let path=network.design.paths[id],current[id]?.path==path {reference.roads[k].path=path}
        }
        return cost(from:reference)
    }
}
extension Network {
    func newFold(over previous:Network)->Bool {
        !design.constrained.isSubset(of:previous.design.constrained)
    }
}
