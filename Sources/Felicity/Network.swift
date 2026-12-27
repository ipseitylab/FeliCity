import Foundation
import simd
import FelicityContracts

struct Arm:Sendable {
  var road:Int
  var along:Int
  var outward:V2
  var pos:Float
  var style:Section
  var mouth:Mouth?
  var displayed:[Int:Int]?
  var mouthOrders:[SectionOrder]?
  var lampLayout:LampLayout?
}
struct LaneEnd:Hashable,Sendable,Codable {var road:Int;var lane:Int;var along:Int}
struct Connector:Sendable {
  var from,to:LaneEnd
  var points:[V3]
}
struct Junction:Sendable {
  var center:V3
  var arms:[Arm]=[]
  var links:[Connector]=[]
  var active:JunctionSettings?
  // Derived, never serialized. A structural edit re-evaluates the incoming
  // approaches even if the intersection has never been selected in the UI.
  var streetProgram:SignalProgram?
  var borrowSites:[BorrowSite]=[]
  var resolvedPockets:[LaneEnd:StagingLane]?
  var returnPoint:MedianNode?
  var controlBoundary=false
  var throughBore=false
  var divider:MedianOpening?
  var rampTies:[RampTie]?
  var terminalAnchor:Float?
  var surfaceTerminal:Bool {terminalAnchor != nil}
  var span:Float {arms.map{$0.style.half}.max() ?? 1}
  var filletDistance:Float=0
  var continuous:Bool {controlBoundary || (returnPoint==nil && arms.count==2 && !ramp && arms[0].road != arms[1].road)}
  var ramp:Bool {!surfaceTerminal && arms.contains{$0.style.kind == .slip}}
  mutating func add(_ r:Road,_ i:Int,_ t:Float) {
    let p=r.path
    let pos=Float(i)+t
    for dir in [-1,1] {
      if arms.contains(where:{$0.road==r.id && $0.along==dir}) {continue}
      var index=clamp(Int(pos.rounded())+dir,0,p.count-1)
      if r.ring && pos<0.2 && dir<0 {index=p.count-2}
      if r.ring && pos>Float(p.count)-1.2 && dir>0 {index=1}
      if !r.ring && ((dir<0 && pos<0.01) || (dir>0 && pos>Float(p.count-1)-0.01)) {continue}
      let delta=p[index].plane-center.plane
      if length(delta)>0.001 {
        arms.append(Arm(road:r.id,along:dir,outward:unit(delta),pos:pos,style:r.section))
      }
    }
  }
  mutating func connect() {
    streetProgram=nil;resolvedPockets=nil
    if let rampTies {links=rampConnections(rampTies);return}
    links=JunctionBuilder(node:self).links()
    resolvePockets()
    prepareSignals()
  }
}
struct Separation:Equatable,Sendable {
  var top,bottom:Int
  var center:V3
  var clearance:Float
  var required:Float
}
struct Pier:Sendable {
  var road:Int;var top:V3;var shift:Float
  var radius:Float=1.76
  var mainTower=false
  var axis=V2(1,0),half:Float=3
  var deckCenter:V3?
  var protected:Int?
  var shoulders:[V3]?
  var portal:PortalSeat?
}
struct Network:Sendable {
  struct Segment:Sendable {var road:Int;var i:Int;var a,b:V3;var half:Float;var covered:Bool=false;var rail:Bool=false}
  var design=RoadDesign()
  var speedDefaults:[RoadClass:Int]?
  var clusters=[Int:[RoadCluster]]()
  var junctions=[Junction]()
  var crossings=[Separation]()
  var piers=[Pier]()
  var longSpans=[Int:[FairwaySpan]]()
  func soffit(_ road:Int,_ index:Int)->Float {longSpans[road]?.first(where:{$0.contains(index)})?.soffit ?? 1.18}
  var unsupported=[V3]()
  var aprons=[Int:[V2]]()
  var cells=[Int:[Segment]]()
  func extraWidth(_ id:Int,_ i:Int,sign:Float)->Float {
    guard !aprons.isEmpty,let offsets=aprons[id],offsets.indices.contains(i) else{return 0}
    return sign<0 ? offsets[i].x:offsets[i].y
  }
  var byRoad=[Int:[Int]]()
  func borrowSite(road:Int,cut:Int)->BorrowSite? {
    for i in byRoad[road] ?? [] {
      if let site=junctions[i].borrowSites.first(where:{$0.road==road && $0.cut==cut}) {return site}
    }
    return nil
  }
  static func key(_ p:V2)->Int {Int(floor(p.x/32))+Int(floor(p.y/32))*2048}
  func around(_ p:V2,_ body:(Segment)->Void) {
    let k=Self.key(p)
    for j in -1...1 { for i in -1...1 { if let list=cells[k+i+j*2048] { for s in list {body(s)} } } }
  }
  func occupied(_ p:V2,except:Int=0,extra:Float=1,surface:Bool=false)->Bool {
    var found=false
    around(p){s in
      if s.road==except || found || (surface && s.covered){return}
      let v=(s.b-s.a).plane,u=clamp(dot(p-s.a.plane,v)/max(length_squared(v),0.00001),0,1)
      let shift=aprons.isEmpty ? 0:extraWidth(s.road,s.i,sign:cross2(v,p-s.a.plane))
      found=distance(s.a.plane+u*v,p)<s.half+extra+shift
    }
    return found
  }
  var affectedRoads=Set<Int>()
  var affectedJunctions=Set<Int>()
  var refreshed=false
  static func junctionKey(_ c:V3)->Int {
    Int((c.x*4).rounded())+Int((c.z*4).rounded())*262144+Int((c.y/2).rounded())*68_719_476_736
  }
  init(_ drawing:Plan,land:Land?=nil,appendingTo prior:Network?=nil,retaining count:Int=0) throws {
    try drawing.validate()
    let layout=RoadDesign(drawing)
    var plan=drawing
    plan.roads=layout.roads(in:drawing)
    var lookup=[Int:Int]()
    var map=[Int:Road]()
    var pairs=0
    let reuse=prior != nil && count>0 && count<plan.roads.count
    let incremental=reuse && !plan.roads.contains(where:{$0.connector != nil}) && plan.roads.prefix(count).allSatisfy{prior?.design.paths[$0.id]==layout.paths[$0.id]}
    if let prior,incremental {
      self=prior
      affectedRoads=Set(plan.roads.dropFirst(count).map(\.id))
      affectedJunctions=[]
      piers=[];unsupported=[]
      for r in plan.roads.prefix(count){map[r.id]=r}
      for i in junctions.indices{lookup[Self.junctionKey(junctions[i].center)]=i}
    }
    design=layout;speedDefaults=plan.speedDefaults
    longSpans=Dictionary(uniqueKeysWithValues:plan.roads.compactMap{road in road.navigation.map{(road.id,$0)}})
    refreshed=reuse
    var changed=Set<Int>()
    for road in plan.roads.dropFirst(incremental ? count:0) {
      let p=road.path
      if p.count>=33 {
        clusters[road.id]=stride(from:0,to:p.count-1,by:24).map{RoadCluster(p,from:$0,to:min(p.count-1,$0+24))}
      }
      for i in 0..<(p.count-1) {
        let a=p[i],b=p[i+1],u=(b-a).plane
        // Index by segment midpoint. Alignment samples are shorter than one bucket.
        guard length(u)<=31 else{throw Violation("invalidRoute")}
        let center=(a.plane+b.plane)/2,key=Self.key(center)
        var candidates=[Segment]()
        around(center){if $0.road != road.id {candidates.append($0)}}
        pairs+=candidates.count
        if pairs>85_000_000 {throw Violation("capacity")}
        for s in candidates {
          let v=(s.b-s.a).plane,den=cross2(u,v),d=(s.a-a).plane
          var t:Float=0,r:Float=0
          guard let other=map[s.road] else{continue}
          // Resolve shared terminals before dividing by the determinant.
          // On long oblique approaches rounding makes collinear segments
          // slightly nonparallel and can put their exact join outside [0,1].
          if i==0 && s.i==other.path.count-2 && distance(a.plane,s.b.plane)<0.03 {r=1}
          else if i==p.count-2 && s.i==0 && distance(b.plane,s.a.plane)<0.03 {t=1}
          else if i==0 && s.i==0 && distance(a.plane,s.a.plane)<0.03 {}
          else if i==p.count-2 && s.i==other.path.count-2 && distance(b.plane,s.b.plane)<0.03 {t=1;r=1}
          else {
            guard abs(den)>=1e-6 else{continue}
            t=cross2(d,v)/den;r=cross2(d,u)/den
            if min(t,r) < -0.001 || max(t,r)>1.001 {continue}
          }
          let q=lerp(a,b,clamp(t,0,1)),w=lerp(s.a,s.b,clamp(r,0,1))
          // A nearly parallel pair can produce two plausible fractions
          // that resolve to distinct points. Do not connect those lanes.
          guard distance_squared(q.plane,w.plane)<0.08*0.08 else{continue}
          let gap=abs(q.y-w.y)
          if gap>1.5 {
            let above=q.y>w.y
            let top=above ? road.id:s.road,bottom=above ? s.road:road.id
            if crossings.last.map({$0.top==top && $0.bottom==bottom && distance_squared($0.center.plane,q.plane)<0.04})==true {continue}
            crossings.append(Separation(top:top,bottom:bottom,center:above ? q:w,
                clearance:gap-soffit(top,above ? i:s.i),required:(above ? other : road).section.kind == .rail ? 6.5:4.8))
            continue
          }
          // The tie has its own lane-level merge, but the same ramp can
          // pass over its host again on a flyover. Record that clearance.
          if road.connector?.touches(s.road)==true || other.connector?.touches(road.id)==true {continue}
          let c=(q+w)*0.5
          let nodeKey=Self.junctionKey(c)
          let id=lookup[nodeKey] ?? junctions.count
          if id==junctions.count {
            guard id<65536 else{throw Violation("capacity")}
            lookup[nodeKey]=id;junctions.append(Junction(center:c))
          }
          if incremental {
            changed.insert(id);affectedRoads.insert(s.road)
          }
          junctions[id].add(road,i,t)
          junctions[id].add(other,s.i,r)
          if junctions[id].arms.count>12 {throw Violation("capacity")}
        }
        cells[key,default:[]].append(Segment(road:road.id,i:i,a:a,b:b,half:road.section.half,covered:road.span(at:i) == .tunnel && road.span(at:i-2) == .tunnel && road.span(at:i+2) == .tunnel,rail:road.section.kind == .rail))
      }
      map[road.id]=road
    }
    for ramp in plan.roads where ramp.connector != nil {try attach(ramp,map,to:&lookup)}
    if incremental{
      affectedJunctions=changed
      for j in changed {for a in junctions[j].arms {affectedRoads.insert(a.road)}}
      // A newly inserted mouth may shorten the immediately adjacent corners.
      for id in affectedRoads {
        for j in byRoad[id] ?? [] where changed.contains(where:{k in
          distance_squared(junctions[j].center,junctions[k].center)<260*260
        }) {affectedJunctions.insert(j)}
      }
      for j in affectedJunctions {
        for i in junctions[j].arms.indices {junctions[j].arms[i].mouth=nil}
        junctions[j].filletDistance=0;junctions[j].active=nil
      }
    }
    var policies=[Int:[JunctionSettings]]()
    for settings in plan.junctionSettings ?? [] {policies[Self.key(settings.anchor.plane),default:[]].append(settings)}
    var stations=[Int:[Float]]()
    for node in junctions where !node.continuous {
      for arm in node.arms {stations[arm.road,default:[]].append(arm.pos)}
    }
    var total=0
    if reuse && !incremental {
      affectedRoads=Set(plan.roads.map(\.id));affectedJunctions=Set(junctions.indices)
    }
    for j in junctions.indices {
      if incremental && !affectedJunctions.contains(j) {
        total+=junctions[j].links.count
        continue
      }
      let arms=junctions[j].arms
      junctions[j].throughBore=junctions[j].continuous && arms.allSatisfy{arm in
        guard let r=map[arm.road] else{return false}
        return r.span(at:arm.along>0 ? 0:r.path.count-2) == .tunnel
      }
      if junctions[j].continuous {
        let tangent=layout.directions[arms[0].id] ?? unit(arms[0].outward-arms[1].outward)
        if length_squared(tangent)>0.9 {
          junctions[j].arms[0].outward=tangent;junctions[j].arms[1].outward = -tangent
        }
        junctions[j].filletDistance=layout.setbacks[arms[0].id] ?? 0
      }
      if !policies.isEmpty {
        let node=junctions[j],position=Self.key(node.center.plane)
        var score=Float.infinity
        for y in -1...1 {for x in -1...1 {
          guard let options=policies[position+2048*y+x] else{continue}
          for setting in options where setting.matches(node) {
            let d=distance_squared(setting.anchor,node.center)
            if d<score {score=d;junctions[j].active=setting}
          }
        }}
      }
      junctions[j].design(map,stations:stations)
      junctions[j].samplePolicies(map)
      junctions[j].connect()
      total+=junctions[j].links.count
      guard total<=350_000 else {throw Violation("capacity")}
      for id in Set(junctions[j].arms.map(\.road)){
        if !incremental || byRoad[id]?.contains(j) != true {byRoad[id,default:[]].append(j)}
      }
    }
    guard total<=350_000 else{throw Violation("capacity")}
    if incremental {
      let direct=affectedRoads
      for index in affectedJunctions {
        for arm in junctions[index].arms {affectedRoads.insert(arm.road)}
      }
      for id in direct {byRoad[id]?.sort()}
    }
    // The cut is located relative to a fitted stop bar. Resolve it only
    // after all mouths and the by-road index have been assembled.
    var refresh=Set<Int>()
    for i in junctions.indices where !junctions[i].borrowSites.isEmpty {
      junctions[i].borrowSites=[];refresh.insert(i)
    }
    for road in plan.roads where road.openings?.contains(where:{$0.borrow != nil})==true {
      let axis=Chainage(fitted(road))
      for gate in road.openings ?? [] where gate.borrow != nil {
        if let site=road.borrowSite(gate,net:self,axis:axis) {
          junctions[site.junction].borrowSites.append(site)
          refresh.insert(site.junction)
        }
      }
    }
    for i in refresh {junctions[i].prepareSignals()}
    for road in plan.roads where road.reservation != nil || byRoad[road.id]?.contains(where:{i in
      junctions[i].rampTies?.contains(where:{$0.host==road.id && ($0.lower ? $0.link.edge>0:$0.link.upperEdge != nil)})==true
    })==true {
      let flares=(byRoad[road.id] ?? []).flatMap{junctions[$0].rampTies ?? []}.compactMap{RampVerge($0,road)}
      if flares.isEmpty {continue}
      let ruler=Chainage(fitted(road))
      aprons[road.id]=ruler.stations.map{m in
        var pair=V2.zero
        for f in flares {
          let i=f.side<0 ? 0:1
          pair[i]=max(pair[i],max(f.shift(m),max(f.shift(m-2),f.shift(m+2))))
        }
        return pair
      }
    }
    guard let land else{return}
    let foundations=PierSolver(self,plan.roads)
    for road in plan.roads {
      var run:Float=0
      let alignment=fitted(road)
      var forbidden=IndexSet()
      if let spans=road.navigation {
        let ruler=Chainage(alignment)
        for main in spans {
          let minS=ruler.stations[main.from]-min(56,main.width*0.36)
          let maxS=ruler.stations[main.to]+min(56,main.width*0.36)
          forbidden.insert(integersIn:ruler.index(minS)...(ruler.index(maxS)+1))
          for i in [main.from,main.to] {
            let n=ruler.normal(ruler.stations[i])
            for sign:Float in [-1,1] {
              let foot=alignment[i]+xyz(n*sign*(road.section.half+main.support*0.62),0)
              piers.append(Pier(road:road.id,top:foot,shift:0,radius:main.support+1.52,mainTower:true))
            }
          }
        }
      }
      for i in 1..<alignment.count {
        if forbidden.contains(i) {run=0;continue}
        let p=alignment[i]
        guard road.onBridge(i,p,land),p.y-land.h(p.plane)>1.6 else{run=0;continue}
        run+=distance(alignment[i-1],p)
        if run<30 {continue}
        run=0
        var placed=false
        for step in 0...20 {
          let j=i+(step%2==0 ? step/2 : -(step+1)/2)
          if j<1 || forbidden.contains(j) || !road.path.indices.contains(j) || !road.onBridge(j,alignment[j],land){continue}
          let q=alignment[j]
          if q.y-land.h(q.plane)<1.6 || distance(p,q)>25 {continue}
          if piers.suffix(4).contains(where:{$0.road==road.id && distance($0.top.plane,q.plane)<12}) {continue}
          let tangent=unit((alignment[min(alignment.count-1,j+1)]-alignment[j-1]).plane)
          if var pier=foundations.supports(q,axis:tangent,road:road,map:map,net:self,land:land) {
            pier.shift=distance(p,pier.top);piers.append(pier);placed=true;break
          }
        }
        if !placed,let link=road.connector {
          placed=supportMerge(p,link,alignment)
        }
        if !placed,(road.section.profile == .bridge && road.section.stacking == .independent ||
                     road.connector?.bend != nil || (byRoad[road.id] ?? []).contains{junctions[$0].rampTies != nil}),
           let support=foundations.spanOver(alignment,i,road:road,map:map,net:self,land:land){
          piers.append(contentsOf:support);placed=true
        }
        if !placed,road.connector != nil,
           let pier=foundations.cantilever(alignment,i,road:road,net:self,land:land){
          piers.append(pier);placed=true
        }
        if !placed {unsupported.append(p)}
      }
    }
  }
  static func bridge(_ s:Section,_ p:V3,_ land:Land)->Bool {
    s.profile == .bridge || (s.profile == .automatic && (land.depth(p.plane)>0.4 || p.y-land.h(p.plane)>5.5))
  }
  /// Only one exact end frame exists for a pair of joined sections. Do not
  /// independently estimate two secants on opposite sides of a curve.
  func normals(_ road:Road,_ xy:[V2])->[V2] {
    var frames=xy.indices.map{perp(Alignment.tangent(xy,$0))}
    if road.ring {
      frames[0]=perp(unit(xy[1]-xy[xy.count-2]));frames[xy.count-1]=frames[0]
    } else {
      for j in byRoad[road.id] ?? [] {
        let node=junctions[j]
        if !node.continuous {continue}
        guard let leg=node.arms.first(where:{$0.road==road.id}) else{continue}
        frames[leg.along>0 ? 0:xy.count-1]=perp(leg.outward)*Float(leg.along)
      }
    }
    return frames
  }
  func fitted(_ road:Road)->[V3] {
    var points=design.alignment(road)
    for j in byRoad[road.id] ?? [] {
      let n=junctions[j]
      let span=n.span
      let flat=max(span+4,n.arms.filter{$0.road==road.id}.compactMap{$0.mouth?.reach}.max() ?? 0)
      if n.continuous || n.rampTies != nil {continue}
      for i in points.indices {
        let d=distance(points[i].plane,n.center.plane)
        if d<flat+span*4+20 {
          let keep=smooth((d-flat)/max(12,span*1.5))
          points[i].y=mixF(n.center.y,points[i].y,keep)
        }
      }
    }
    // The level pads of two nearby junctions may overlap a bend. Pin both
    // sides to the same end elevation, without flattening the entire curve.
    for j in byRoad[road.id] ?? [] {
      let n=junctions[j]
      guard n.continuous,let a=n.arms.first(where:{$0.road==road.id}) else{continue}
      let idx=a.along>0 ? 0:points.count-1
      let diff=n.center.y-points[idx].y
      if abs(diff)>0.0001 {
        let blend=min(18,distance(points[0],points.last!)*0.46)
        for k in 1..<points.count {
          let i=idx+k*a.along,d=distance(points[i].plane,n.center.plane)
          if d>=blend {break}
          points[i].y+=diff*(1-smooth(d/blend))
        }
      }
      points[idx].y=n.center.y
    }
    for j in byRoad[road.id] ?? [] {
      let n=junctions[j]
      if !n.paved {continue}
      for a in n.arms where a.road==road.id {
        if let m=a.mouth {points[m.index].y=n.center.y}
      }
    }
    // The logical split stays on the trunk axis. The physical slip comes
    // off the outer lane, with a zero-derivative lateral transition at each end.
    if road.section.kind == .slip && !road.ring && road.connector==nil {
      let n=points.count
      let start=road.path[0].plane,end=road.path[n-1].plane
      let blend=max(15,min(100,distance(start,end)*0.48))
      for j in byRoad[road.id] ?? [] {
        let node=junctions[j]
        guard let host=node.arms.first(where:{$0.road != road.id && $0.style.kind != .slip}) else{continue}
        let from=distance(node.center.plane,start)<1
        if !from && distance(node.center.plane,end)>1 {continue}
        let tangent=from ? unit(road.path[1].plane-start):unit(end-road.path[n-2].plane)
        let axis=dot(tangent,host.outward)>0 ? host.outward:-host.outward
        let dir=perp(axis)
        let destination=from ? end:start
        let sign:Float=dot(destination-node.center.plane,dir)<0 ? -1:1
        let lateral=dir*sign*(host.style.asphalt*0.5-0.32)
        for index in points.indices {
          let delta=distance(road.path[index].plane,node.center.plane)
          let displacement=lateral*(1-smooth(delta/blend))
          points[index]+=xyz(displacement,0.08*(1-smooth(delta/blend)))
        }
      }
    }
    return points
  }
  func engineered(_ plan:Plan,_ land:Land,over prepared:GroundSurface?=nil,for subset:Set<Int>?=nil)->GroundSurface {
    var field=prepared ?? GroundSurface(land)
    var grading=RoadGrading()
    var influence=[Float](repeating:0,count:Land.count)
    for road in plan.roads {
      let s=road.section,path=fitted(road)
      for i in 1..<path.count {
        let a=path[i-1],b=path[i]
        if road.onBridge(i,(a+b)/2,land) || road.span(at:i-1) == .tunnel {continue}
        let fill=max(0,b.y-land.h(b.plane))
        let shoulder:Float
        switch road.bank(i-1) {
        case .wall:shoulder=1.45
        case .mesh:shoulder=clamp(abs(b.y-land.h(b.plane))*1.45+1.8,3.8,44)
        case .natural:shoulder=s.profile == .quay ? 3:max(5,fill*1.8)
        }
        let growth=aprons[road.id]?[i] ?? .zero
        let margin=s.half+simd_reduce_max(growth)+shoulder+3
        let shift=xyz(perp(unit((b-a).plane))*((growth.y-growth.x)*0.5),0)
        grading.add(a+shift,b+shift,radius:s.half+(growth.x+growth.y)*0.5,shoulder:shoulder,keepWet:s.profile == .automatic)
        Land.box(a.plane,b.plane,margin){k,p in
          if s.profile == .automatic && land.water[k].x>0.01 {return}
          let v=(b-a).plane
          let u=clamp(dot(p-a.plane,v)/max(length_squared(v),1e-6),0,1)
          let q=lerp(a,b,u)
          let d=distance(p,q.plane)-s.half-(cross2(v,p-a.plane)<0 ? growth.x:growth.y)
          let f=1-smooth((d-2)/shoulder)
          if f>influence[k] || (f==1 && q.y-0.65<field[k]) {
            field[k]=mixF(prepared?[k] ?? land.bed[k],q.y-0.65,f);influence[k]=f
          }
        }
      }
    }
    for node in junctions where node.paved {
      if let subset,!node.arms.contains(where:{subset.contains($0.road)}){continue}
      if land.h(node.center.plane)-node.center.y>7 && node.arms.allSatisfy({$0.style.profile == .automatic || $0.style.profile == .tunnel}) {continue}
      let span=node.span
      let radius=span+2.5
      let p=node.center.plane
      grading.add(node.center,node.center,radius:radius-2,shoulder:5,keepWet:false)
      Land.box(p,p,radius+5){i,q in
        let weight=1-smooth((distance(p,q)-radius)/5)
        field[i]=mixF(field[i],node.center.y-0.67,weight)
      }
    }
    var foundation=land
    foundation.region=field.region
    field.region=grading.compile(foundation)
    field.levees(land.devices)
    return field
  }
}

struct Survey:Sendable {
  var civil=CrossingPreview()
  var meters:Float=0,grade:Float=0,radius:Float = .infinity,clearance:Float = .infinity
  var unsafe=false
  init(_ path:[V3]=[],_ plan:Plan?=nil,skip:Int=0){
    for i in path.indices.dropFirst(){
      let u=(path[i]-path[i-1]).plane
      meters+=length(u)
      grade=max(grade,abs(path[i].y-path[i-1].y)/max(0.001,length(u))*100)
      if i>1 {
        let v=(path[i-1]-path[i-2]).plane
        let den=2*abs(cross2(u,v))
        if den>0.0001 {radius=min(radius,length(u)*length(v)*length(u+v)/den)}
      }
      if let plan,let hit=plan.nearest(path[i].plane,limit:2.2,skip:skip) {
        let gap=abs(hit.point.y-path[i].y)
        if gap>1.5 {clearance=min(clearance,gap-0.9);unsafe=unsafe || gap<5.7}
      }
    }
  }
}
