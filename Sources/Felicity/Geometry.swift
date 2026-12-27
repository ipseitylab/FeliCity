import Foundation
import simd
import FelicityContracts

struct Batch:Sendable {
  static let vertexCount=384
  var sphere:V4
  var args:SIMD4<UInt32>
}
struct Geometry:Sendable {
  var verts=VertexSlab()
  var moving=SpanMesh()
  var batches=[Batch]()
  var forest=VertexSlab()
  var lamps=[V3]()
  var roadside=RoadsidePlan()
  var treeMask=[UInt32]()
  var rockCuts=[V4]()
  var cityMesh=Neighborhood()
  var cache=GeometryIndex()
  var reduced=false
  private var liveConcertVenue:Int?
  var floor:GroundSurface
  var wallLength:Float=0,fillLength:Float=0,quayLength:Float=0
  var clipped=false
  static let limit=5_000_000
  private init(land:Land){floor=GroundSurface(land)}
  init(_ city:City,net:Network,preview:Set<Int>?=nil,reusing previous:Geometry?=nil)throws{
    self.init(land:city.land)
    do {
      try build(city,net:net,preview:preview,reusing:previous)
    }catch let issue as Violation where issue==Violation("capacity") && preview==nil && cityMesh.active && !reduced {
      // Counts alone cannot predict the cost of detailed junctions. Drop
      // every partial buffer and cache before one lower-detail attempt.
      try Task.checkCancellation()
      self=Geometry(land:city.land)
      reduced=true
      try build(city,net:net,preview:nil,reusing:nil)
    }
  }
  private mutating func build(_ city:City,net:Network,preview:Set<Int>?,reusing previous:Geometry?)throws{
    let plan=city.plan,land=city.land
    var footprint=Set<Int>()
    let old=try prepareFoundation(city,net,preview,previous,&footprint)
    try Task.checkCancellation()
    floor=net.engineered(plan,land,over:floor,for:preview)
    if preview==nil {cache.estates.seat(&floor,land:land);access(net,plan);railAccess(city,net,&footprint)}
    try buildRoadSurfaces(plan,land,city.town,net,preview,old)
    if preview==nil {overhead(net,plan.roads)}
    try Task.checkCancellation()
    try buildJunctions(city,net,preview,old)
    if preview != nil {
      try shoulderPreview(plan,land,net)
      return
    }
    // The horizon samples neighbouring terrain, which can change even if
    // this particular road was reused. Keep it out of the road cache.
    for road in plan.roads where road.border != nil {
      for tail in [false,true] where road.isGate(tail:tail) {
        gateBackdrop(road,net.fitted(road),tail:tail)
      }
    }
    guard !clipped else{throw Violation("capacity")}
    assembleBatches()
    try placeVegetation(city,net,old,footprint)
  }
  // Scope each phase to its working data. A background preview can arrive
  // here with another full scene live on the same worker thread.
  private mutating func prepareFoundation(_ city:City,_ net:Network,_ preview:Set<Int>?,_ previous:Geometry?,_ footprint:inout Set<Int>)throws->Geometry? {
    let plan=city.plan,land=city.land
    liveConcertVenue=city.town.liveConcertVenue
    let n=city.town.lots.count
    if preview==nil {
      roadside.junctions=net.junctions
      for road in plan.roads {roadside.register(road,net:net)}
      roadside.refreshBus(city.town.lines,plan,net)
    }
    cityMesh.active=preview==nil && (n>750 || net.junctions.count>165 || plan.roads.reduce(0){$0+$1.path.count}>12500)
    reduced=cityMesh.active && (reduced || net.junctions.count>2800 || n>25000)
    let old=preview==nil && net.refreshed && previous?.cache.foundation != nil &&
      previous?.liveConcertVenue==liveConcertVenue && previous?.cityMesh.active==cityMesh.active && previous?.reduced==reduced ? previous:nil
    if preview==nil {
      cache.parcels=previous?.cache.parcels ?? ParcelIndex(city.town.lots)
      treeMask=coverMask(city,network:net)
      rockCuts=RockCuts.encode(plan.roads,net)
      if let old,let foundation=old.cache.foundation {
        floor=foundation
        try reuseProperties(old)
        footprint=old.cache.footprint
      }else{
        try installProperties(city,&footprint)
      }
      if old==nil {
        stationGround(city,&footprint)
        aviationGround(city,&footprint,net)
        if city.town.campuses != nil {for lot in city.town.lots where lot.wing?.approach != nil {innerStreet(lot,land,&footprint)}}
      }
      cache.propertyPaths=cache.estates.footways
      cache.foundation=floor;cache.properties=marker;cache.footprint=footprint
    }
    return old
  }
  private mutating func installProperties(_ city:City,_ footprint:inout Set<Int>)throws {
    let plan=city.plan,land=city.land
    dress(city)
    waterEquipment(land)
    let roadByID=Dictionary(uniqueKeysWithValues:plan.roads.map{($0.id,$0)})
    for lotIndex in city.town.lots.indices {
      let lot=city.town.lots[lotIndex]
      let surveyed=land.h(lot.center)
      let axis=roadByID[lot.road]?.path ?? []
      let grade=axis.isEmpty ? surveyed:axis[clamp(lot.index,0,axis.count-1)].y
      let base=lot.buildingGrade(surveyed,street:grade)
      let driveway=PropertyDrive.valid(lot) && !lot.damaged && lot.born+3<=city.town.hour ? lot.drivePlan:nil
      if lot.edition != nil || lot.kind == .garage || (!cityMesh.active && driveway != nil) {
        cache.estates.add(BuiltPlot(outline:Plot(lot),lot:lot.id,front:lot.wing?.approach==nil ? lot.road:0,base:base,drive:driveway))
      }
      preparePad(lot,base,land,&footprint)
      if !parkAttraction(lot,base:base+0.16,hour:city.town.hour) &&
         !installModel(lot,base:base+0.16,hour:city.town.hour,index:lotIndex,art:city.art,concertLive:lot.id==liveConcertVenue) &&
         (!cityMesh.active || !cityBlock(lot,hour:city.town.hour)){building(lot,hour:city.town.hour)}
      if let driveway {
        installGate(lot,driveway,at:base+0.16)
        cache.estates.connect(lot,driveway)
      }
      if clipped {throw Violation("capacity")}
    }
  }
  private mutating func preparePad(_ lot:Lot,_ base:Float,_ land:Land,_ footprint:inout Set<Int>){
      let center=lot.center,tangent=lot.tangent
      let dimensions=lot.footprint*0.5
      let radius=lot.edition==nil ? 19:length(dimensions)+6.5
      floor.region.edit(center,center,radius,core:land.bed){p,h in
        let delta=p-center
        let edge=max(abs(dot(delta,tangent))-dimensions.x,abs(dot(delta,perp(tangent)))-dimensions.y)
        return mixF(h,base,1-smooth(edge/5))
      }
      Land.box(center,center,radius){i,p in
        let d=p-center
        let edge=max(abs(dot(d,tangent))-dimensions.x,abs(dot(d,perp(tangent)))-dimensions.y)
        let mix=1-smooth(edge/5)
        if edge<1.5 {footprint.insert(i)}
        if mix>0 {floor[i]=mixF(floor[i],base,mix)}
      }
  }
  private mutating func buildRoadSurfaces(_ plan:Plan,_ land:Land,_ town:Town,_ net:Network,_ preview:Set<Int>?,_ old:Geometry?)throws {
    let parking=KerbExclusions(town,plots:cache.estates)
    for road in plan.roads {
      let from=marker
      defer{cache.roads[road.id]=MeshPiece(first:from,last:marker)}
      if let old,town.harbor?.span(road.id)==nil,!net.affectedRoads.contains(road.id),let prior=old.cache.roads[road.id] {
        try copy(old,prior);continue
      }
      markKerb(road,net,parking)
      bridgeApproaches(road,net,land)
      if road.navigation==nil && road.openings==nil && avenue(road,net,land) {continue}
      let start=verts.count
      pave(road,net,land,town)
      if let navigation=road.navigation {
        let rail=Chainage(net.fitted(road))
        for main in navigation {fixedFabric(main,section:road.section,rail:rail)}
      }
      if let span=town.harbor?.span(road.id),preview==nil {
        try moving.cut(span,from:&verts,at:start)
        spanTowers(span)
      }else if let raised=town.lift[road.id],road.section.profile == .bridge {
        let path=net.fitted(road),i=path.count/2,o=path[i]
        let along=unit((path[min(path.count-1,i+1)]-path[i-1]).plane)
        let span=min(24,distance(path.first!,path.last!)*0.28)
        if raised {
          let end=verts.count
          for k in stride(from:start,to:end,by:3) where k+2<end {
            let centre=(verts[k]+verts[k+1]+verts[k+2]).xyz3/3
            if abs(dot(centre.plane-o.plane,along))<span {
              for j in k...k+2 {verts[j].y+=14}
            }
          }
        }
        for dir:Float in [-1,1] {
          for side:Float in [-1,1] {
            let p=o.plane+along*dir*span+perp(along)*side*(road.section.half+1.4)
            post(p,Land.sample(floor,p)-2,o.y+22,1.32,0x596062)
            post(p,o.y+22,o.y+23.4,1.61,0xcd7a33)
          }
        }
      }
      if clipped {throw Violation("capacity")}
    }
  }
  private mutating func buildJunctions(_ city:City,_ net:Network,_ preview:Set<Int>?,_ old:Geometry?)throws {
    if let preview {
      let keys=Set(preview.flatMap{net.byRoad[$0] ?? []})
      for j in keys.sorted(){intersection(net.junctions[j])}
    }else{
      cache.nodes.reserveCapacity(net.junctions.count)
      for j in net.junctions.indices {
        let from=marker
        if let old,old.cache.nodes.indices.contains(j),!net.affectedJunctions.contains(j) {
          try copy(old,old.cache.nodes[j])
        }else{intersection(net.junctions[j])}
        guard !clipped else{throw Violation("capacity")}
        cache.nodes.append(MeshPiece(first:from,last:marker))
      }
    }
    if preview==nil {railStructures(city,net)}
    for pier in net.piers where !pier.mainTower && preview?.contains(pier.road) != false {
      if let b=city.town.harbor?.span(pier.road),abs(b.local(pier.top).x)<=b.radius+1.9 {continue}
      let h=Land.sample(floor,pier.top.plane)
      concretePier(pier,ground:h)
    }
    if clipped {throw Violation("capacity")}
  }
  private mutating func shoulderPreview(_ plan:Plan,_ land:Land,_ net:Network)throws {
    // A continuous ribbon along the graded shoulder avoids a sawtooth
    // highlight at the discrete four-metre height-field boundary.
    for road in plan.roads {
      let path=net.fitted(road),xy=path.map(\.plane)
      let frames=net.normals(road,xy)
      for side:Float in [-1,1] {
        var previous:(V3,V3)?
        for i in path.indices {
          let p=path[i]
          let n=frames[i]*side
          let deck=p+xyz(n*road.section.half,-0.04)
          let delta=p.y-land.h(deck.plane)
          let half=road.section.half+clamp(abs(delta)*1.45,0.35,12)
          let q=p.plane+n*half
          let foot=xyz(q,Land.sample(floor,q))
          if let (last,toe)=previous,!road.onBridge(i,p,land),road.span(at:i-1) != .tunnel {
            quad(last,deck,foot,toe,delta>0 ? 0x84926b:0x88694d)
          }
          previous=(deck,foot)
        }
      }
    }
    guard !clipped else{throw Violation("capacity")}
  }
  private mutating func assembleBatches() {
    // Group geometry into locally bounded commands. Terrain tiles use the same command stream.
    batches.reserveCapacity((verts.count+Batch.vertexCount-1)/Batch.vertexCount+2048)
    for first in stride(from:0,to:verts.count,by:Batch.vertexCount) {
      let end=min(verts.count,first+Batch.vertexCount)
      var a=V3(repeating:Float.infinity),b = -a
      for i in first..<end {
        let v=V3(verts[i].x,verts[i].y,verts[i].z);a=simd_min(a,v);b=simd_max(b,v)
      }
      batches.append(Batch(sphere:V4((a+b)/2,distance(a,b)/2),args:[UInt32(first),UInt32(end-first),0,0]))
    }
    for j in 0..<32 {
      for i in 0..<32 {
        let mid=(j*16+8)*Land.n+i*16+8,p=Land.point(mid)
        let id=UInt32(j*32+i+1)
        let sphere=V4(xyz(p,floor[mid]),93)
        batches.append(Batch(sphere:sphere,args:[0,1536,id,0]))
        batches.append(Batch(sphere:sphere,args:[0,1536,id+1024,1]))
      }
    }
  }
  private mutating func placeVegetation(_ city:City,_ net:Network,_ old:Geometry?,_ footprint:Set<Int>)throws {
    let plan=city.plan,land=city.land
    let begin=marker
    defer{cache.plants=MeshPiece(first:begin,last:marker)}
    if let old,let plants=old.cache.plants,!plan.roads.contains(where:{r in
      net.affectedRoads.contains(r.id) && r.path.contains(where:{simd_reduce_max(abs($0.plane))<Land.half+95})
    }) {
      try copy(old,plants)
      return
    }
    let platforms=roadside.stops.compactMap(\.groundAccess)
    let canopy=land.region.sheet.manifest.canopy
    var shoreCells=[Int]()
    for i in Land.n..<Land.count-Land.n where i%Land.n>0 && i%Land.n<Land.n-1 {
      if floor[i]>0 && (floor[i-1]<=0 || floor[i+1]<=0 || floor[i-Land.n]<=0 || floor[i+Land.n]<=0) {shoreCells.append(i)}
    }
    for i in 0..<min(12000,shoreCells.count*6) {
      let p=Land.point(shoreCells[i%shoreCells.count])+V2(hashF(i*5),hashF(i+830))*13-6.5
      let x=p.x,z=p.y
      let h=Land.sample(floor,p)
      guard h > -1.6 && h < 1.65 && !net.occupied(p,extra:1),
            city.town.harbor?.parts.contains(where:{$0.plot.contains(p,extra:2)}) != true else{continue}
      let radius=0.2+pow(hashF(i+227),3)*1.52
      forest.append(V4(x,h-0.065,z,-radius))
      if i%11==0 && h>0.35 && canopy>0.3 {forest.append(V4(x,h-0.3,z,2.8+hashF(i+31)*2))}
    }
    var airside=city.town.harbor?.parts.map(\.plot) ?? []
    for campus in city.town.estates {
      guard let airport=campus.flights else{continue}
      airside.append(contentsOf:airport.clearZones)
    }
    for i in 0..<Int(56000*canopy) {
      let p=V2(hashF(3*i+13),hashF(3*i+14))*2040-1020
      let h=Land.sample(floor,p)
      if h<1.2 || land.water[Land.index(p)].x>0.02 || noise(p/92+V2(2,8))+noise(p/33)*0.45<0.68 {continue}
      if footprint.contains(Land.index(p)) || platforms.contains(where:{distance_squared($0,p)<13*13}) || net.occupied(p,extra:2.8,surface:true) || airside.contains(where:{$0.contains(p)}) {continue}
      let size=4+hashF(3*i+15)*10
      forest.append(V4(xyz(p,h-0.4),size))
    }
  }
  mutating func tri(_ a:V3,_ b:V3,_ c:V3,_ color:Int) {
    guard verts.count+3<Self.limit else{clipped=true;return}
    let f=Float(color)
    verts.append(V4(a,f));verts.append(V4(b,f));verts.append(V4(c,f))
  }
  mutating func quad(_ a:V3,_ b:V3,_ c:V3,_ d:V3,_ color:Int) {
    tri(a,b,c,color);tri(a,c,d,color)
  }
  mutating func post(_ p:V2,_ low:Float,_ high:Float,_ r:Float,_ color:Int) {
    let sides = r<0.4 ? 4:8
    var a=p+V2(r,0)
    for i in 1...sides {
      let angle=2*Float.pi*Float(i)/Float(sides)
      let b=p+V2(cos(angle),sin(angle))*r
      quad(xyz(a,low),xyz(a,high),xyz(b,high),xyz(b,low),color)
      tri(xyz(p,high),xyz(a,high),xyz(b,high),color);a=b
    }
  }
  mutating func pave(_ road:Road,_ net:Network,_ land:Land,_ town:Town) {
    let s=road.section,layout=road.section.layout
    let nodes=(net.byRoad[road.id] ?? []).map{net.junctions[$0]}
    let physical=net.fitted(road)
    finishEnds(road,physical,net,land)
    if s.kind == .rail {contactLine(road,Chainage(physical),net)}
    if road.hasTunnel {bore(road,physical,net.normals(road,physical.map(\.plane)),nodes)}
    let excluded=nodes.reduce(into:Set<Int>()){$0.formUnion($1.hiddenSegments(road.id,last:physical.count-1))}
    var sweep=RoadRibbon(road,net,physical,excluded,fine:true)
    sweep.splitCurbs(road,cache.estates)
    let path=sweep.path,hide=sweep.hidden
    let xy=path.map(\.plane)
    var station=[Float](repeating:0,count:path.count)
    for i in 1..<path.count {station[i]=station[i-1]+distance(xy[i-1],xy[i])}
    let total=station.last!
    var width=[Float](repeating:1,count:path.count)
    var clear=[Bool](repeating:false,count:path.count)
    for i in path.indices {
      for n in nodes {
        let d=distance(xy[i],n.center.plane)
        if d>max(90,n.span*4){continue}
        if !n.paved && d<n.span+5 && !n.ramp && n.arms.count>2 {clear[i]=true}
      }
      if s.kind == .slip {
        let l=min(65,total*0.32)
        let taper=min(station[i],total-station[i])
        if let r=road.connector {
          let nose=r.diamond ? (r.climbing ? total-station[i]:station[i]):taper
          width[i]=max(0.02,smooth(nose/(r.taper*0.55)))
        }else if !nodes.isEmpty {width[i]=max(0.05,smooth(taper/l))}
      }
    }
    let normal=zip(sweep.normals,width).map{$0*$1}
    let terminals=nodes.filter{$0.ramp && $0.rampTies==nil}
    let inlets=nodes.flatMap{$0.rampTies ?? []}.filter{$0.host==road.id}
    let blend=SectionBlend(road,nodes,station:station,physical:physical)
    var stops=StopStreet(road.id,path,roadside.stops,section:s)
    if s.profile == .bridge && s.stacking == .independent && s.walk && !s.barrier {
      terminalWalks(Chainage(path),section:s,town:town,land:land,stops:&stops)
    }
    lanePaint(road,nodes:nodes,ribbon:sweep,physical:physical,blend:blend)
    gore(road,path,width,nodes,net)
    if let link=road.connector {mergeRails(link,road,path,station,normal,net)}
    var lastTree:Float=0,lastLight:Float=0
    let light=s.lampFooting
    let middle=road.openings==nil ? nil:s.middleEdges
    if let middle {markOpening(road,axis:Chainage(path),edges:middle)}
    for i in 1..<path.count {
      if clipped{return}
      if hide.contains(i){continue}
      let a=path[i-1],b=path[i],m=(a+b)*0.5
      let na=normal[i-1],nb=normal[i],edge=s.asphalt/2
      let at=clear[i] || clear[i-1]
      let bridge=road.onBridge(sweep.source(i),m,land)
      let source=sweep.source(i)-1
      let tunnel=road.hasTunnel && road.span(at:source) == .tunnel
      let portal=road.hasTunnel && (road.span(at:source-4) == .tunnel || road.span(at:source+4) == .tunnel)
      let run=station[i]-station[i-1]
      let phase=station[i]
      let occupied=stops.crowded(phase-run*0.5)
      let cut=road.medianClear(phase-0.5*run)
      let approach=nodes.contains{n in n.arms.contains{arm in arm.road==road.id && (arm.mouth.map{distance($0.stop,m.plane)<18} ?? false)}}
      let merge=terminals.contains{distance($0.center.plane,m.plane)<58}
      let rampStart=road.connector.map{r in
        let nose=r.diamond ? (r.climbing ? total-phase:phase):min(phase,total-phase)
        return nose<r.taper*0.735
      } ?? false
      func port(_ side:Float)->Bool {inlets.contains{$0.open(phase,side)}}
      let lo=blend.sample(station[i-1]),hi=blend.sample(station[i])
      let shifting=lo != nil || hi != nil
      func p(_ side:Float,_ height:Float,_ t:Float)->V3 {
        if shifting {
          return lerp(a+xyz(na*(lo?.offset(side) ?? side),height),b+xyz(nb*(hi?.offset(side) ?? side),height),t)
        }
        return lerp(a,b,t)+xyz(lerp(na,nb,t)*side,height)
      }
      func band(_ left:Float,_ right:Float,_ h:Float,_ color:Int,_ start:Float=0,_ end:Float=1) {
        quad(p(left,h,start),p(right,h,start),p(right,h,end),p(left,h,end),color)
      }
      func panel(_ x:Float,_ bottom:Float,_ top:Float,_ color:Int){
        quad(p(x,bottom,0),p(x,bottom,1),p(x,top,1),p(x,top,0),color)
      }
      func broken(_ x0:Float,_ x1:Float,_ width:Float,_ color:Int,_ painted:Float,_ period:Float){
        let start=station[i-1]
        for cycle in Int(start/period)...Int(phase/period){
          let lo=max(start,Float(cycle)*period),hi=min(phase,Float(cycle)*period+painted)
          if hi>lo {
            let u=(lo-start)/run,v=(hi-start)/run
            stripe(p(mixF(x0,x1,u),0.091,u),p(mixF(x0,x1,v),0.091,v),width,color)
          }
        }
      }
      if !s.custom && s.kind != .rail {
        let l=PavementFinish.asphalt(-s.half,width:s.lane,median:s.divide>0,centered:s.lanes%2 != 0)
        let r=PavementFinish.asphalt(s.half,width:s.lane,median:s.divide>0,centered:s.lanes%2 != 0)
        asphalt(p(-s.half,0,0),p(s.half,0,0),p(s.half,0,1),p(-s.half,0,1),left:l,right:r)
      }else{band(-s.half,s.half,0,s.kind == .rail ? 0x77746b:0x474e53)}
      if shifting {
        for sign:Float in [-1,1] {
          let d0=lo?.shift ?? .init(),d1=hi?.shift ?? .init()
          let left=sign<0
          let x=left ? d0.left:d0.right,y=left ? d1.left:d1.right
          if max(x,y)<0.002 {continue}
          let split=left ? min(d0.minimum,d1.minimum):max(d0.maximum,d1.maximum)
          let d=V3(0,0.048,0)
          let u=a+xyz(na*split,0),v=b+xyz(nb*split,0)
          let aa=u+xyz(na*sign*x,0),bb=v+xyz(nb*sign*y,0)
          quad(u,aa,bb,v,0x4e5457)
          if !port(sign) && min(x,y)>1.2 {
            let offset=sign*0.56
            let f=u+xyz(na*offset,0),g=v+xyz(nb*offset,0)
            quad(f+d,aa+d,bb+d,g+d,0x7c8170)
            stripe(f+d,g+d,0.22,0xc4c1af)
            if min(x,y)>2.2 {
              let h=V3(0,0.26,0)
              quad(f+d,g+d,g+h,f+h,0x888c82)
              stripe(f+h,g+h,0.28,0xd0cbbd)
            }
          }
        }
      }
      let apron:CurbApron=(bridge || tunnel || at || occupied || merge || cache.estates.cuts.isEmpty) ?
        .flat:CurbApron(road:road.id,section:s,estates:cache.estates,a:a.plane,b:b.plane,na:na,nb:nb)
      let gates=CurbGaps(s,apron.openings),dropped=CurbGaps(s,apron.sides)
      func sidewalk(_ inner:Float,_ outer:Float,_ part:Strip) {
        apron.pave(inner,outer,part){start,end,left,right,tone in
          quad(p(start,left.x,0),p(end,right.x,0),p(end,right.y,1),p(start,left.y,1),tone)
        }
      }
      if s.custom && !at {
        if !stops.crossings.isEmpty {
          for (stop,crossing) in stops.crossings where abs(stop-phase+run*0.5)<21+run*0.5 {
            crossing.paint(from:phase-run,to:phase,at:stop) {x,y,t,u in
              band(x,y,0.068,0xe1dfd5,t,u)
            }
          }
        }
        for (ordinal,lane) in layout.enumerated() {
          let part=lane.strip,x=lane.center,l=lane.left,r=lane.right
          if cut,let middle,x>middle.x,x<middle.y {continue}
          if part.kind == .sidewalk && dropped.interrupts(x) {
            sidewalk(x<0 ? r:l,x<0 ? l:r,part)
            continue
          }
          if gates.interrupts(x) && part.kind == .green {
            band(l,r,0.048,PavementFinish.coating(Strip(.drive),0x595a5b))
            continue
          }
          if occupied && (part.kind == .green || part.kind == .parking || part.kind == .shoulder) &&
              stops.boarding(x,phase-run/2) {
            band(l,r,0.175,PavementFinish.coating(Strip(.sidewalk),0xb6b4ab))
            for e in [l,r] {panel(e,0,0.178,0x8c908c)}
            let step=x<0 ? r-0.17:l+0.17
            band(step-0.099,step+0.099,0.192,0xe6bc60)
            continue
          }
          switch part.kind {
          case .drive:
            if part.paint != nil {band(l,r,0.031,PavementFinish.coating(part,0x474e53))}
            else {
              let left=PavementFinish.asphalt(l-x,width:part.width),right=PavementFinish.asphalt(r-x,width:part.width)
              asphalt(p(l,0.016,0),p(r,0.016,0),p(r,0.016,1),p(l,0.016,1),left:left,right:right)
            }
          case .bus,.nonMotor,.brtLane:
            let tone=part.kind == .brtLane ? 0x9e493b:part.kind == .bus ? 0x8e4838:0x38666a
            band(l,r,0.045,PavementFinish.coating(part,tone))
          case .brtPlatform:
            let active=stops.platform(x,from:phase-run,to:phase)
            band(l,r,0.19,PavementFinish.coating(part,active ? 0xb7b6ab:0x929795))
            for e in [l,r] {panel(e,0,0.19,0x8c9090)}
            let left=ordinal>0 && layout[ordinal-1].strip.kind == .brtLane
            if active {
              if left {band(l+0.218,l+0.461,0.202,0xe1be5c)}
              if ordinal+1<layout.count && layout[ordinal+1].strip.kind == .brtLane {
                band(r-0.461,r-0.218,0.202,0xe1be5c)
              }
            }else if part.paint==nil && !tunnel && !bridge && !merge && !approach {
              band(l+0.32,r-0.32,0.203,PavementFinish.coating(Strip(.green),0x677847))
              for e in [l+0.26,r-0.26] {
                band(e-0.07,e+0.07,0.25,0xb4b6a9)
                panel(e,0.188,0.25,0x93958a)
              }
            }else{
              let seam=left ? l+0.78:r-0.78
              band(seam-0.041,seam+0.041,0.199,0x747974)
              if Int(phase/4) != Int(station[i-1]/4) {band(l,r,0.198,0x818689,0,min(1,0.032/max(run,0.1)))}
            }
          case .sidewalk:
            band(l,r,0.18,PavementFinish.coating(part,0xc3bfae))
            for e in [l,r] {panel(e,0,0.18,0x878982);band(e-0.06,e+0.06,0.19,0xcccabf)}
          case .green:
            if stops.passage(x<0 ? -1:1,phase-run/2,padding:run*0.46) {
              band(l,r,0.073,0x969793);continue
            }
            band(l,r,0.17,PavementFinish.coating(part,tunnel ? 0x585f5e:0x638249))
            for e in [l,r] {panel(e,0,0.23,0x929384);band(e-0.085,e+0.085,0.24,0xb0b2a9)}
            if !occupied && !tunnel && !portal && !bridge && !approach && !shifting && part.width>1.6 && phase-lastTree>14 && (total-phase)>4 {
              let treePos=p(x,0.06,0.5)
              forest.append(V4(treePos.x,treePos.y,treePos.z,4.3+hashF(i)*2.2))
            }
          case .parking:
            band(l,r,0.035,PavementFinish.coating(part,0x595a5b))
          case .pierReserve:
            band(l,r,0.17,PavementFinish.coating(part,0x999c93))
            for side:Float in [-1,1] {
              let edge=x+side*(part.width*0.5-0.22)
              for delta:Float in [-0.15,0.15] {panel(edge+delta,0,0.51,0x80847e)}
              band(edge-0.15,edge+0.15,0.51,0xbebeb1)
              if Int(station[i-1]/4.2) != Int(phase/4.2) {
                let offset=edge+side*0.156
                let t=min(1,0.53/max(0.01,run))
                quad(p(offset,0.24,0),p(offset,0.47,0),p(offset,0.47,t),p(offset,0.24,t),0xe8b454)
              }
            }
          case .shoulder:band(l,r,0.029,PavementFinish.coating(part,0x525458))
          case .railTrack:
            band(l,r,0.04,PavementFinish.coating(part,0x787269))
            for dx:Float in [-0.76,0.76] {band(x+dx-0.09,x+dx+0.09,0.12,0xbdbfbe)}
            for k in 0...2 {let t=Float(k)/3;band(l+0.19,r-0.19,0.07,0x4e4236,t,t+0.074)}
          }
          if part.kind.active {
            // Exactly one boundary per pair, including a dashed separator
            // between equal-direction bus lanes and an opposing divider.
            let tidal=s.tidalBoundary(l)
            let edgeShift=max(abs((lo?.shift.delta(l) ?? 0)-(lo?.shift.delta(l-0.025) ?? 0)),abs((hi?.shift.delta(l+0.025) ?? 0)-(hi?.shift.delta(l-0.025) ?? 0)))
            if edgeShift>0.02 {
              if port(l<0 ? -1:1) {
                broken(l-0.14,l-0.14,0.16,0xeae9dd,1.9,4.3);broken(l+0.14,l+0.14,0.16,0xeae9dd,1.9,4.3)
              }else{
                band(l-0.19,l-0.05,0.087,0xe6e3d6);band(l+0.05,l+0.19,0.087,0xe6e3d6)
              }
            }else if gates.interrupts(l) && !tidal {
              // Vehicles yield across the cycle track. Keep its colored bed.
            }else if tidal {
              for dx:Float in [-0.164,0.164] {broken(l+dx,l+dx,0.132,0xe9c269,3.64,6.7)}
            }else if ordinal==0 || !layout[ordinal-1].strip.kind.active {
              if port(-1) && part.kind == .drive && l<0 {broken(l+0.14,l+0.14,0.17,0xf1eddd,1.7,4)}
              else{band(l+0.05,l+0.19,0.084,0xe6e3d6)}
            }else{
              let prev=layout[ordinal-1].strip
              if prev.direction != part.direction {
                for x in [l-0.132,l+0.132] {band(x-0.065,x+0.065,0.094,0xf2ce80)}
              }else if prev.kind==part.kind && !approach && (lo?.map==nil && hi?.map==nil) {
                broken(l,l,0.169,0xe6e3d6,3.6,8)
              }else {band(l-0.091,l+0.091,0.084,0xe6e3d6)}
            }
            if ordinal+1==layout.count || !layout[ordinal+1].strip.kind.active {
              if gates.interrupts(r) && !s.tidalBoundary(r) {continue}
              if s.tidalBoundary(r) {
                for dx:Float in [-0.163,0.163] {broken(r+dx,r+dx,0.132,0xe9c269,3.64,6.7)}
              }else if port(1) && part.kind == .drive && r>0 {broken(r-0.14,r-0.14,0.17,0xf1eddd,1.7,4)}
              else{band(r-0.19,r-0.05,0.084,0xe6e3d6)}
            }
          }
        }
      }
      if !at && !s.custom && s.kind != .rail {
        if !rampStart {
          for side:Float in [-1,1] {
            let x=side*(edge-0.33)
            if gates.has(side) {continue}
            if merge || port(side) {broken(x,x,0.21,0xebeadd,1.9,4.2)}
            else{band(x-0.104,x+0.104,0.055,0xecebdc)}
          }
        }
        for lane in 1..<s.lanes {
          let center=lane==s.lanes/2
          let x=s.offset(lane)-s.lane/2
          if center && cut {continue}
          if center && s.median {
            band(-s.divide/2,s.divide/2,0.105,bridge ? 0x8c9292:0x6c8144)
            if bridge {
              band(-0.275,0.275,0.87,0xc3c7be)
              for sign:Float in [-1,1] {
                let foot=sign*0.43,rail=sign*0.275
                quad(p(foot,0.105,0),p(foot,0.105,1),p(rail,0.87,1),p(rail,0.87,0),0x999e98)
              }
            }
            for sign:Float in [-1,1] {let h=sign*s.divide/2;band(h-0.17,h+0.17,0.14,0xc0b7a4)}
          }else if s.tidalBoundary(x) {
            for dx:Float in [-0.16,0.16] {broken(x+dx,x+dx,0.137,0xe9c269,3.64,6.7)}
          }else if center && s.way == .both {
            band(x-0.135,x+0.135,0.07,0xf4ce75)
          }else{
            if approach || shifting {band(x-0.083,x+0.083,0.078,0xeae9e2)}
            else {broken(x,x,0.17,0xeae9e2,merge ? 2:3.5,merge ? 4:8)}
          }
        }
      }
      if !s.custom && s.kind == .rail {
        for lane in 0..<s.lanes {
          let x=s.offset(lane)
          let detailed = !reduced && !cityMesh.active
          band(x-1.54,x+1.54,0.027,bridge ? 0x999891:0x696761)
          for dx:Float in [-0.754,0.754] {
            let e=x+dx
            band(e-0.062,e+0.062,0.15,0xa7adb0)
            if detailed {
              band(e-0.116,e+0.116,0.089,0x554840)
              panel(e+0.043,0.073,0.15,0x6d5850);panel(e-0.043,0.073,0.15,0x6d5850)
            }
          }
          let pitch:Float=0.656
          for j in Int(station[i-1]/pitch)...Int(phase/pitch) {
            let at=Float(j)*pitch
            let lo=max(0,(at-station[i-1])/run),hi=min(1,(at+0.213-station[i-1])/run)
            if hi>lo {band(x-1.282,x+1.282,0.076,0x9f9d91,lo,hi)}
          }
        }
      }
      let fill=m.y-land.h(m.plane)
      if fill>0.7 && !bridge {fillLength+=run}
      for sign:Float in [-1,1] {
        let outer=sign*s.half,inner=sign*edge
        let side=p(outer,0,0.5)
        let h=land.h(side.plane+unit(nb)*sign*4)
        let water=land.depth(side.plane+unit(nb)*sign*6)
        let opening=gates.has(sign)
        if s.walk && !s.custom && !at && !merge {
          if dropped.has(sign) {
            sidewalk(inner,outer,Strip(.sidewalk))
          }else{
            band(inner,outer,0.18,PavementFinish.coating(Strip(.sidewalk),0xc3bfae));panel(inner,0,0.18,0x888779)
            band(inner,inner+sign*0.24,0.205,0xe4e0ce)
          }
        }
        if tunnel || (at && !bridge) {continue}
        if bridge {
          if port(sign) || (rampStart && (sign<0 || min(phase,total-phase)<(road.connector?.taper ?? 0)*0.48)) {
            panel(outer,-0.88,-0.012,0x878a84)
            continue
          }
          panel(outer,-0.88,0.22,0x95998e)
          band(outer-sign*0.4,outer,0.22,0xb9b5ab)
          func rail(_ start:Float,_ end:Float) {
            for y:Float in [0.45,0.78,1.14] {
              quad(p(outer,y-0.075,start),p(outer,y-0.075,end),p(outer,y,end),p(outer,y,start),0x858989)
              band(outer-sign*0.11,outer,y,0xb4b7b3,start,end)
            }
            let pier=p(outer,0,start)
            post(pier.plane,pier.y+0.16,pier.y+1.15,0.09,0x777e7b)
            if end<0.999 {
              let q=p(outer,0,end);post(q.plane,q.y+0.16,q.y+1.15,0.09,0x777e7b)
            }
          }
          if occupied {
            for part in stops.rails(sign,phase-run,phase) {rail(part.lowerBound,part.upperBound)}
          }else{rail(0,1)}
          panel(outer-sign*1.35,-1.16,-0.85,0x61645e)
          band(outer-sign*1.8,outer-sign*1.1,-1.16,0x6e706a)
        } else if road.bank(sweep.source(i)-1) != .natural && !opening {
          let start=p(outer,0.025,0),end=p(outer,0.025,1)
          buildBank(road.bank(sweep.source(i)-1),start,end,na*sign,nb*sign,land:land,phase:phase)
        } else if s.profile == .quay || (water>0.1 && h<m.y) {
          let low=min(-0.65,h-m.y-1)
          panel(outer,low,0.16,0x948c7b)
          band(outer,outer-sign*0.83,0.21,0xd0cbbd)
          quayLength+=run
        } else if h>m.y+0.65 && !opening && !cache.estates.close(side.plane,within:4.18) {
          cutWall(p(outer,0,0),p(outer,0,1),na*sign,nb*sign,land)
          wallLength+=run
        } else if fill>0.45 && !cache.estates.close(side.plane,within:5.8) {
          let foot=outer+sign*max(fill*1.9,3)
          let f0=p(foot,0,0),f1=p(foot,0,1)
          quad(p(outer,0,0),p(outer,0,1),xyz(f1.plane,floor.height(f1.plane)-0.1),xyz(f0.plane,floor.height(f0.plane)-0.1),0x658256)
        }
        if !at && !merge && !opening && !port(sign) && !stops.passage(sign,phase-run/2,padding:run/2) && s.barrier {
          panel(outer,0,3.3,0x729299)
          if i%2==0 {post(p(outer,0,0).plane,a.y,a.y+3.45,0.13,0xc6cdca)}
        }
        if !occupied && !at && !merge && !bridge && !approach && !portal && h<=m.y+0.65 && road.bank(source) == .natural && s.trees && phase-lastTree>14 && (total-phase)>4 {
          let q=p(outer+sign*1.8,0,0)
          if !opening && !cache.estates.close(q.plane,within:2.3) {forest.append(V4(q.x,Land.sample(floor,q.plane)-0.3,q.z,5.9+hashF(i)*1.8))}
        }
      }
      if !at && (s.trees || s.custom) && phase-lastTree>14 {lastTree=phase}
      if !stops.pole(phase-run) && !tunnel && !portal && !at && !approach && !port(1) && s.lamps && !road.medianClear(station[i-1],margin:3) && phase-lastLight>31 && total-phase>3.8 &&
          (light.double || !cache.estates.entrance(p(s.half,0,0).plane,road:road.id)) {
        let q=p(light.offset,0,0)
        let top=q.y+7.6
        post(q.plane,q.y,q.y+0.65,0.17,0x4e5050)
        post(q.plane,q.y+0.62,top,0.078,0x616869)
        for sign:Float in (light.double ? [-1,1]:[-1]) {
          let end=q+xyz(na*sign*1.64,7.85)
          let root=xyz(q.plane,top),v=V3(0,0.09,0)
          let width=xyz(unit((b-a).plane)*0.16,0)
          quad(root,root+v,end+v,end,0x828682);quad(root-width*0.32,root+width*0.32,end+width*0.32,end-width*0.32,0x747b7b)
          let tip=end+xyz(na*sign*0.89,0)
          lamps.append((end+tip)*0.5)
          quad(end-width,end+width,tip+width,tip-width,0xffedbc)
          for mult:Float in [-1,1] {let side=width*mult;quad(end+side,end+side+v,tip+side+v,tip+side,0x50595a)}
          quad(end-width+v,end+width+v,tip+width+v,tip-width+v,0x757d7b)
        }
        lastLight=phase
      }
      if bridge {band(-s.half,s.half,-0.88,0x717678)}
    }
  }
}

extension Geometry {
  /// Paint in the lane's own frame, including the grade and travel direction.
  mutating func stencil(_ type:StripKind,origin:V3,forward:V3,right:V3,color:Int=0xe3e2d5) {
    func stroke(_ a:V2,_ b:V2,_ w:Float) {
      let normal=perp(unit(b-a))*w
      func map(_ p:V2)->V3 {origin+p.x*right+p.y*forward}
      quad(map(a-normal),map(a+normal),map(b+normal),map(b-normal),color)
    }
    if type.busway {
      var glyphs:[[V2]]=[
        [[0,0],[0,1],[0.74,1],[1,0.9],[1,0.62],[0.7,0.5],[0,0.5],[0.7,0.5],[1,0.38],[1,0.1],[0.75,0],[0,0]],
        [[0,1],[0,0.13],[0.24,0],[0.78,0],[1,0.13],[1,1]],
        [[1,0.92],[0.76,1],[0.18,1],[0,0.91],[0,0.64],[0.22,0.53],[0.82,0.48],[1,0.37],[1,0.1],[0.76,0],[0.16,0],[0,0.08]]
      ]
      if type == .brtLane {
        glyphs[1]=[[0,0],[0,1],[0.72,1],[1,0.88],[1,0.66],[0.72,0.52],[0,0.52],[0.46,0.52],[1,0]]
        glyphs[2]=[[0,1],[1,1],[0.5,1],[0.5,0]]
      }
      for (i,glyph) in glyphs.enumerated(){
        let points=glyph.map{$0*V2(0.52,1.85)+V2(Float(i)*0.83-1.09,-0.925)}
        for j in 1..<points.count {stroke(points[j-1],points[j],0.065)}
      }
    }else{
      for x:Float in [-0.56,0.56]{
        var prev=V2(x+0.37,-0.3)
        for i in 1...16 {
          let a=Float(i)*Float.pi/8
          let next=V2(x+0.37*cos(a),-0.3+0.43*sin(a))
          stroke(prev,next,0.05);prev=next
        }
      }
      let frame:[V2]=[[-0.56,-0.3],[-0.24,0.38],[0.26,0.38],[0,-0.3],[-0.56,-0.3],[0,-0.3],[-0.24,0.38],[-0.32,0.54]]
      for i in 1..<frame.count {stroke(frame[i-1],frame[i],0.053)}
      stroke([0.56,-0.3],[0.17,0.77],0.06);stroke([0.17,0.77],[0.47,0.77],0.06)
      stroke([-0.54,0.54],[-0.09,0.54],0.06)
      if type == .nonMotor {
        let flash:[V2]=[[0.19,1.81],[-0.18,1.38],[0.17,1.38],[-0.2,0.96]]
        for i in 1..<flash.count {stroke(flash[i-1],flash[i],0.063)}
      }
    }
  }
}
