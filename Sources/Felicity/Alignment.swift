import Foundation
import simd
import FelicityContracts

enum DrawMode:String,Codable,CaseIterable,Sendable { case straight,arc,spline,parallel,grid,roundabout,ramp,replace,erase,adaptiveHub,engineered }
enum RoadClass:String,Codable,CaseIterable,Sendable { case street,avenue,freeway,slip,rail }
enum Direction:String,Codable,CaseIterable,Sendable { case both,forward,reverse }
enum Profile:String,Codable,CaseIterable,Sendable { case automatic,grade,bridge,tunnel,quay }
struct LaneControl:Codable,Equatable,Sendable {
  var limit=0,allowCars=true,allowFreight=true
  var permissions:VehicleSet?
  var tidal:Reversal?
  var pocket:Staging?
  var destination:Int?
  var lane:Int?
}
struct Section:Codable,Equatable,Sendable {
  var stacking:StackMode?
  var crossDesign:CrossDesign?
  var water:WaterDesign?
  var ducts:Conduits?
  var ending:RoadEnd?
  var parts:[Strip]?
  var laneControl:[Int:LaneControl]?
  var corners:Float?
  var crosswalk:Bool?
  var rightLane:RightLaneMode?
  var zoning:Int?
  var kind:RoadClass = .avenue
  var lanes=4
  var way:Direction = .both
  var median=true,walk=true,barrier=false,trees=true,lamps=true
  var profile:Profile = .automatic
  var elevation:Float=0
  var lane:Float {kind == .rail ? 4.4 : (kind == .freeway ? 3.75:3.3)}
  var divide:Float {median && lanes>1 ? 2.2:0}
  var verge:Float {kind == .freeway ? 2.4:0.5}
  var asphalt:Float {parts?.reduce(Float(0),{$0+$1.width}) ?? (Float(lanes)*lane+divide+2*verge)}
  var half:Float {asphalt/2+(walk && !custom ? 2:0)}
  static func preset(_ kind:RoadClass)->Self {
    var s=Section()
    s.kind=kind
    switch kind{
    case .avenue:break
    case .street:s.lanes=2;s.median=false;s.trees=false
    case .freeway:s.lanes=6;s.walk=false;s.trees=false;s.lamps=false
    case .slip:s.lanes=1;s.way = .forward;s.median=false;s.walk=false;s.trees=false;s.lamps=false
    case .rail:s.lanes=2;s.median=false;s.walk=false;s.trees=false;s.lamps=false
    }
    return s
  }
  func sign(_ laneIndex:Int)->Int {
    if custom {return traveling[laneIndex].strip.direction}
    if way == .reverse {return -1}
    if way == .forward || lanes==1 {return 1}
    return laneIndex < lanes/2 ? -1 : 1
  }
  func offset(_ i:Int)->Float {
    if custom {return traveling[i].center}
    return (Float(i)+0.5-Float(lanes)*0.5)*lane + (i<lanes/2 ? -0.5:0.5)*divide
  }
}
struct Road:Codable,Equatable,Sendable {
  var id:Int
  var path:[V3]
  var section:Section
  var ring:Bool=false
  var group:Int=0
  var orders:[SectionOrder]?
  var works:[CivilSpan]?
  var navigation:[FairwaySpan]?
  var openings:[MedianOpening]?
  var connector:StackRamp?
  var reservation:ColumnReservation?
  var crossOrders:[TransferOrder]?
  var border:BorderReserve?
  var banks:[BankTreatment]?
  var manual:EngineeredRoute?
  var collector:HubCollector?
}
struct Hit:Sendable {
  var road:Int
  var i:Int
  var t:Float
  var point:V3
  var tangent:V2
  var dist:Float
}
struct Plan:Codable,Equatable,Sendable {
  var roads:[Road]=[]
  var nextID=1
  var junctionSettings:[JunctionSettings]?
  var speedDefaults:[RoadClass:Int]?
  static let maxRoads=16_384,maxSamples=1_200_000
  func nearest(_ p:V2,limit:Float=24,skip:Int=0)->Hit? {
    var result:Hit?
    for road in roads where road.id != skip {
      for i in 1..<road.path.count {
        let a=road.path[i-1],b=road.path[i],v=(b-a).plane
        let t=clamp(dot(p-a.plane,v)/max(0.00001,length_squared(v)),0,1)
        let q=lerp(a,b,t),d=distance(q.plane,p)
        if d < (result?.dist ?? limit) {
          result=Hit(road:road.id,i:i,t:t,point:q,tangent:unit(v),dist:d)
        }
      }
    }
    return result
  }
  func validate() throws {
    guard speedDefaults?.values.allSatisfy(PostedLimit.validDefault) != false else{throw Violation("invalidRoute")}
    guard (junctionSettings?.count ?? 0)<=65536,junctionSettings?.allSatisfy(\.valid) != false else {throw Violation("invalidSignal")}
    guard roads.count<=Self.maxRoads, roads.reduce(0,{$0+$1.path.count})<=Self.maxSamples,
          Set(roads.map(\.id)).count == roads.count, nextID>0,nextID<1_000_000_000 else {throw Violation("capacity")}
    for r in roads {
      guard r.id>0,r.id<nextID,r.path.count>=2,r.path.count<=8192,
          (r.orders?.count ?? 0)<=1024,r.orders?.allSatisfy(\.valid) != false,
          (r.banks?.count ?? r.path.count-1)==r.path.count-1,r.manual?.valid != false,r.collector?.valid != false,r.border?.valid(r) != false,r.surveyed,r.spansValid,r.section.valid,r.cutsValid,(1...8).contains(r.section.lanes),abs(r.section.elevation)<=60,
          r.path.allSatisfy({abs($0.x)<=WorldScale.half && abs($0.z)<=WorldScale.half && abs($0.y)<=300}),
          zip(r.path,r.path.dropFirst()).allSatisfy({distance($0.plane,$1.plane)>0.003})
      else {throw Violation("invalidRoute")}
    }
    if roads.contains(where:{$0.reservation != nil || $0.connector != nil || $0.crossOrders != nil}) {try validateStacks()}
  }
  mutating func add(_ path:[V3],_ style:Section,ring:Bool=false,group:Int=0) {
    roads.append(Road(id:nextID,path:path,section:style,ring:ring,group:group))
    nextID+=1
  }
  mutating func editMember(_ idx:Int,_ mode:DrawMode,_ style:Section,_ land:Land,_ existing:Network?,
                           _ waterTraffic:[NavigationTrack],preserveProfile:Bool=false)throws {
      if roads[idx].border != nil && (mode == .erase || !style.canServeBorder) {throw Violation("borderProtected")}
      var style=style
      if preserveProfile {style.keepStructure(of:roads[idx].section)}
      let changed=roads[idx].id
      if mode == .erase {eraseMember(changed)}
      else {
        let old=roads[idx],delta=style.elevation-old.section.elevation
        guard old.connector==nil else{throw Violation("editRampAnchors")}
        roads[idx].section=style
        roads[idx].collector=nil
        if !style.allowsMedian {roads[idx].openings=nil}
        let reroute=style.profile != old.section.profile || style.water != old.section.water
        if !preserveProfile && (reroute || old.navigation != nil) && !old.ring {
          let a=nearest(old.path.first!.plane,limit:1.2,skip:old.id)?.point.y
          let b=nearest(old.path.last!.plane,limit:1.2,skip:old.id)?.point.y
          roads[idx].path=Alignment.grade(old.path.map(\.plane),style,land,from:a,to:b)
        }else if delta != 0 {for j in roads[idx].path.indices {roads[idx].path[j].y += delta}}
        if !preserveProfile && (reroute || delta != 0 || old.hasTunnel || old.navigation != nil) {
          let pinned=(nearest(old.path[0].plane,limit:1.2,skip:old.id) != nil,nearest(old.path.last!.plane,limit:1.2,skip:old.id) != nil)
          try roads[idx].fitWaterfront(land,traffic:waterTraffic,pinned:pinned)
        }
        try rebuildStack(changed,land,existing)
      }
  }
  mutating func make(_ mode:DrawMode,_ anchors:[V2],_ style:Section,_ land:Land,
                     gap:Float=38,grid:Int=3,radius:Float=30,gridAngle:Float=0,existing:Network?=nil,waterTraffic:[NavigationTrack]=[],protecting:Town?=nil,
                     levels:[RoadLevel]=[]) throws {
    guard let a=anchors.first,let b=anchors.last,anchors.allSatisfy({ abs($0.x)<=WorldScale.half && abs($0.y)<=WorldScale.half }),
          anchors.count<=128,(1...12).contains(grid),gap>=0,
          levels.isEmpty || (mode.usesRoadLevels && levels.count==anchors.count &&
            levels.allSatisfy({abs($0.offset)<=60 && abs($0.tie ?? 0)<=300})) else {throw Violation("invalidRoute")}
    guard anchors.allSatisfy({land.territory.allows($0)}) else{throw Violation("tileBoundary")}
    if mode == .engineered {
      let net=try existing ?? Network(self,land:land)
      let form:Formation=style.profile == .bridge ? .manualDeck:style.profile == .tunnel ? .coveredBore:.followGrade
      let points=anchors.map{SurveyStake(point:xyz($0,land.h($0)+0.32+style.elevation),incoming:form)}
      try EngineeredRoute(stakes:points).apply(to:&self,net:net,land:land,style:style,protecting:protecting)
      return
    }
    if mode == .adaptiveHub {
      let net=try existing ?? Network(self)
      let center=InterchangeSite.snap(a,in:net,range:36) ?? a
      var hub=InterchangeDraft(InterchangeSite(at:center,plan:self,net:net,land:land))
      if radius>=120 {hub.radius=radius}
      if let kind=style.crossDesign {hub.design=kind}
      if style.elevation>=7 {hub.height=style.elevation}
      try hub.apply(to:&self,land:land,net:net,protecting:protecting)
      return
    }
    if mode == .replace || mode == .erase {
      if anchors.count==2 {
        let net=try existing ?? Network(self,land:land)
        guard let start=net.editMark(a,plan:self,land:land,level:.visibleRoad,magnet:2),
              let end=net.editMark(b,plan:self,land:land,level:.visibleRoad,magnet:2,preferred:start.road) else{throw Violation("pickRoad")}
        _=try edit(net.between(start,end,plan:self),mode:mode,style:style,land:land,net:net,town:protecting ?? Town())
      }else {
        guard let hit=pickLevel(a,style,existing), let idx=roads.firstIndex(where:{$0.id==hit.road}) else{throw Violation("pickRoad")}
        if mode == .erase,roads[idx].regionMaintained,roads[idx].border != nil {
          let net=try existing ?? Network(self,land:land)
          let axis=Chainage(net.design.alignment(roads[idx]))
          try edit([RoadRange(hit.road,0,axis.length)],mode:mode,style:style,land:land,net:net,town:protecting ?? Town())
          return
        }
        var next=self
        try next.editMember(idx,mode,style,land,existing,waterTraffic)
        try next.validate()
        self=next
      }
      try validate();return
    }
    if mode == .straight,existing?.retraces(a,b,elevation:style.elevation,roads:roads)==true {throw Violation("roadOverlap")}
    if mode != .parallel {existing?.adoptCurves([a,b],in:&self)}
    if mode == .roundabout {
      try insertRing(at:a,radius:radius,section:style,land:land)
      try validate();return
    }
    guard anchors.count>=2,zip(anchors,anchors.dropFirst()).allSatisfy({distance($0,$1)>1}) else{throw Violation("short")}
    var s=style
    let group=nextID
    func route(_ p:[V2],_ style:Section,reversed:Bool=false)throws->[V3] {
      if !levels.isEmpty {
        var heights=levels
        if reversed {heights.reverse()}
        if mode != .spline {heights=[heights[0],heights.last!]}
        // Parallel roads are picked by their shared centreline, so find
        // each carriageway's own end on the offset curve.
        for j in [0,heights.count-1] where heights[j].tie==nil {
          let point=j==0 ? p[0]:p.last!
          guard let h=nearest(point,limit:1.2) else{continue}
          let target=heights[j].height(point,style,land)
          if abs(h.point.y-target)<1.5 {heights[j].tie=h.point.y}
        }
        return try Alignment.drawnGrade(p,style,land,anchors:anchors,levels:heights)
      }
      func mate(_ point:V2)->Hit? {
        guard let hit=nearest(point,limit:1.2) else{return nil}
        if abs(hit.point.y-land.h(point)-style.elevation-0.32)<5.7 {return hit}
        return levelHit(point,elevation:style.elevation,limit:1.2)
      }
      let h1=mate(p.first!),h2=mate(p.last!)
      return Alignment.grade(p,style,land,from:h1?.point.y,to:h2?.point.y)
    }
    switch mode {
    case .grid:
      let u=V2(cos(gridAngle),sin(gridAngle)),v=perp(u)
      let w=dot(b-a,u)*u,d=dot(b-a,v)*v
      guard min(length(w),length(d))/Float(grid) >= s.half*2+5 else{throw Violation("tightGrid")}
      let parts=try gridPieces(from:a,width:w,depth:d,divisions:grid,style:s)
      for p in parts {add(try route(p,s),s,group:group)}
    case .parallel:
      let p=Alignment.spline(anchors)
      s.way = .forward
      let shift=max(gap/2,s.half+1.5)
      let sideA=try Alignment.offset(p,shift),sideB=try Alignment.offset(p,-shift)
      let left=try route(sideA,s),right=try route(sideB.reversed(),s,reversed:true)
      add(left,s,group:group)
      add(right,s,group:group)
    case .ramp:
      guard let origin=nearest(a,limit:30),let dest=nearest(b,limit:30),distance(a,b)>30,
            let src=roads.first(where:{$0.id==origin.road}),let dst=roads.first(where:{$0.id==dest.road}) else{throw Violation("rampEnds")}
      s.kind = .slip;s.way = .forward;s.lanes=min(2,s.lanes);s.median=false
      func direction(_ h:Hit,_ r:Road)->V2 {
        let sign:Float = r.section.way == .reverse ? -1 : (r.section.way == .forward || dot(b-a,h.tangent)>0 ? 1:-1)
        return h.tangent*sign
      }
      let u=direction(origin,src),v=direction(dest,dst)
      let p=Alignment.ramp(origin.point.plane,dest.point.plane,u,v,via:anchors.count>2 ? anchors[1]:nil)
      var prof=Alignment.grade(p,s,land,from:origin.point.y,to:dest.point.y)
      for i in prof.indices {
        let t=Float(i)/Float(prof.count-1)
        prof[i].y=mixF(origin.point.y,dest.point.y,smooth(t))+s.elevation*4*t*(1-t)
      }
      add(prof,s)
    case .arc,.spline,.straight:
      func bearing(_ point:V2,_ heading:V2)->V2? {
        guard let hit=nearest(point,limit:0.15) else{return nil}
        let alignment=dot(hit.tangent,unit(heading))
        guard abs(alignment)>0.72 else{return nil}
        return alignment>0 ? hit.tangent:-hit.tangent
      }
      let start=bearing(a,anchors[1]-a)
      let end=bearing(b,b-anchors[anchors.count-2])
      let p:[V2]
      if mode == .arc && anchors.count>2 {
        let control=anchors[1]
        let d=distance(a,control),e=distance(control,b)
        let u=start ?? unit(control-a),v=end ?? unit(b-control)
        let c=a+u*(2*d/3),f=b-v*(2*e/3)
        // Snapping both ends to collinear streets used to flatten the
        // player's arc. Preserve its midpoint and the two end tangents.
        let desired=(a+control*2+b)*0.25
        let offset=desired-Alignment.cubic(a,c,f,b,0.5)
        p=Alignment.sampled(d+e){t in
          let w=4*t*(1-t)
          return Alignment.cubic(a,c,f,b,t)+offset*(w*w)
        }
      }else if mode == .spline {
        p=Alignment.spline(anchors,start:start,end:end)
      }else {p=Alignment.line(a,b)}
      if mode != .straight && p.count>2 {
        for i in 1..<(p.count-1) {
          let left=p[i]-p[i-1],right=p[i+1]-p[i]
          let den=2*abs(cross2(left,right))
          if den>0.0001 && length(left)*length(right)*length(left+right)<den*s.half*1.03 {throw Violation("tightCurve")}
        }
      }
      add(try route(p,s),s)
    default:throw Violation("invalidRoute")
    }
    for i in roads.indices.reversed() {
      if roads[i].id<group {break}
      let made=roads[i]
      if made.section.water?.form.permanent==true || (!waterTraffic.isEmpty || made.path.count>44) && made.section.profile != .grade {
        var pinned=(false,false)
        if (made.section.elevation==0 || !levels.isEmpty) && made.path.contains(where:{land.wetStage($0.plane) != nil}) {
          pinned=(nearest(made.path.first!.plane,limit:1.2,skip:made.id) != nil,nearest(made.path.last!.plane,limit:1.2,skip:made.id) != nil)
        }
        try roads[i].fitWaterfront(land,traffic:waterTraffic,pinned:pinned)
      }else{roads[i].surveyWorks(land)}
      let r=roads[i]
      if !r.path.allSatisfy({land.territory.owns($0.plane,margin:r.section.half)}) {throw Violation("tileBoundary")}
    }
    if mode == .straight || mode == .spline || mode == .arc || mode == .parallel || mode == .grid {
      try designStacks(starting:group,land,existing,protecting:protecting)
    }
    try validate()
  }

  private mutating func insertRing(at point:V2,radius:Float,section:Section,land:Land) throws {
    let graph=try Network(self)
    guard let node=graph.junctions.filter({$0.arms.count>=3}).min(by:{distance($0.center.plane,point)<distance($1.center.plane,point)}),
          distance(node.center.plane,point)<max(radius,28) else {throw Violation("needJunction")}
    var s=section
    s.way = .forward;s.lanes=min(s.lanes,3);s.median=false
    let r=max(s.half*2+5,radius)
    let c=node.center
    var pieces=[Road](),angles=[Float]()
    for road in roads {
      if road.ring || !node.arms.contains(where:{$0.road==road.id}) {pieces.append(road);continue}
      let axis=Chainage(road.path)
      if let border=road.border {
        let pos=axis.closest(c.plane)
        if pos-r<border.head || axis.length-pos-r<border.tail {throw Violation("borderProtected")}
      }
      var part=[V3](),kept=false
      func finish(){
        if part.count>=2 && distance(part[0],part.last!)>1 {
          var item=road;item.path=part;item.surveyWorks(land)
          if road.banks != nil {
            item.banks=zip(part,part.dropFirst()).map{road.bank(axis.index(axis.closest(($0.plane+$1.plane)*0.5)))}
          }
          if let border=road.border {
            let range=RoadRange(road.id,axis.closest(part[0].plane),axis.closest(part.last!.plane))
            item.border=border.slice(range,length:axis.length)
          }
          if kept { item.id=nextID;nextID+=1 }
          kept=true;pieces.append(item)
        }
        part=[]
      }
      for i in road.path.indices {
        let p=road.path[i],outside=distance(p.plane,c.plane)>=r
        if i>0 {
          let q=road.path[i-1],was=distance(q.plane,c.plane)>=r
          if was != outside {
            var low:Float=0,high:Float=1
            for _ in 0..<20 {
              let mid=(low+high)*0.5
              if (distance(lerp(q.plane,p.plane,mid),c.plane)>=r)==was {low=mid} else {high=mid}
            }
            let delta=unit(lerp(q.plane,p.plane,(low+high)/2)-c.plane)
            angles.append(atan2(delta.y,delta.x))
            let contact=xyz(c.plane+delta*r,c.y)
            if let last=part.last,distance(last.plane,contact.plane)<0.04 {part.removeLast()}
            part.append(contact)
            if was {finish()}
          }
        }
        if outside && (part.isEmpty || distance(part.last!.plane,p.plane)>0.04) {part.append(p)}
      }
      finish()
    }
    guard angles.count>=3 else{throw Violation("needJunction")}
    let count=max(64,Int(r*2))
    for i in 0..<count {
      let angle=Float(i)/Float(count)*2*Float.pi-Float.pi
      if !angles.contains(where:{abs(sin(($0-angle)*0.5))*2*r<0.2}) {angles.append(angle)}
    }
    var circle=[V3]()
    for angle in angles.sorted() {
      let p=xyz(c.plane+V2(cos(angle),sin(angle))*r,c.y)
      if circle.isEmpty || distance(circle.last!,p)>0.02 {circle.append(p)}
    }
    if distance(circle.first!,circle.last!)<0.02 {circle.removeLast()}
    circle.append(circle[0]);roads=pieces;add(circle,s,ring:true)
  }
}

enum Alignment {
  static func sampled(_ len:Float,_ f:(Float)->V2)->[V2] {
    let count=clamp(Int(ceil(len/3.5)),2,8191)
    var out=[V2]()
    for i in 0...count {
      let p=f(Float(i)/Float(count))
      if out.isEmpty || distance(out.last!,p)>0.01 {out.append(p)}
    }
    return out
  }
  static func line(_ a:V2,_ b:V2)->[V2] {sampled(distance(a,b)){lerp(a,b,$0)}}
  static func quadratic(_ a:V2,_ c:V2,_ b:V2)->[V2] {
    sampled(distance(a,c)+distance(c,b)){t in lerp(lerp(a,c,t),lerp(c,b,t),t)}
  }
  static func cubic(_ a:V2,_ c:V2,_ d:V2,_ b:V2,_ t:Float)->V2 {
    let e=lerp(c,d,t)
    return lerp(lerp(lerp(a,c,t),e,t),lerp(e,lerp(d,b,t),t),t)
  }
  /// C2 cubic interpolation in cumulative chord length, with optional clamped bearings.
  static func spline(_ points:[V2],start:V2?=nil,end:V2?=nil)->[V2] {
    let n=points.count
    if n<2{return points}
    let h=(1..<n).map{max(0.001,distance(points[$0],points[$0-1]))}
    let delta=(0..<(n-1)).map{(points[$0+1]-points[$0])/h[$0]}
    var upper=Array(repeating:Float(0),count:n)
    var derivative=Array(repeating:V2.zero,count:n)
    derivative[0]=start ?? delta[0]*1.5
    upper[0]=start==nil ? 0.5:0
    for i in 1..<n {
      var left:Float=1,diagonal:Float=2,right:Float=0
      var rhs=delta[i-1]*3
      if i==n-1 {
        if let end {left=0;diagonal=1;rhs=end}
      }else{
        left=h[i];right=h[i-1];diagonal=2*(left+right)
        rhs=(delta[i-1]*left+delta[i]*right)*3
      }
      let scale=1/(diagonal-left*upper[i-1])
      upper[i]=right*scale
      derivative[i]=(rhs-derivative[i-1]*left)*scale
    }
    for i in (0..<(n-1)).reversed(){derivative[i]-=derivative[i+1]*upper[i]}
    var result=[V2]()
    for i in 0..<(n-1) {
      let a=points[i],b=points[i+1]
      let c=a+derivative[i]*(h[i]/3),d=b-derivative[i+1]*(h[i]/3)
      let part=sampled(max(h[i]*1.6,24)){cubic(a,c,d,b,$0)}
      if !result.isEmpty {result.removeLast()}
      result+=part
    }
    return result
  }
  static func ramp(_ a:V2,_ b:V2,_ u:V2,_ v:V2,via:V2?)->[V2] {
    if let via {return spline([a,via,b],start:u,end:v)}
    // Quintic Hermite joins with zero end curvature.
    let d=distance(a,b)
    return sampled(d*1.6){t in
      let t2=t*t,t3=t2*t
      let f=t3*(10+t*(-15+6*t))
      let g=t+t3*(-6+t*(8-3*t))
      let h=t3*(-4+t*(7-3*t))
      return lerp(a,b,f)+(u*g+v*h)*d
    }
  }
  static func tangent(_ p:[V2],_ i:Int)->V2 {
    unit(p[min(i+1,p.count-1)]-p[max(0,i-1)])
  }
  static func offset(_ path:[V2],_ by:Float)throws->[V2] {
    var out=[V2]()
    for i in path.indices {
      let p=path[i]+perp(tangent(path,i))*by
      if i>0 && dot(p-out[i-1],path[i]-path[i-1])<=0 {throw Violation("tightCurve")}
      out.append(p)
    }
    return out
  }

}
