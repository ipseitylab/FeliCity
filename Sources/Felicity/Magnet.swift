import Foundation
import simd
import FelicityContracts

struct Projection {
  let matrix:simd_float4x4
  let origin:V3
  let half:V2
  init(camera:Camera,size:V2) {
    origin=camera.eye
    half=size/2;matrix=camera.matrix(aspect:size.x/max(1,size.y),relativeTo:origin)
  }
  // Match cameraClip in World.metal. Subtracting the eye after a world-space
  // matrix multiply loses several pixels on street furniture near the border.
  @inline(__always) func clip(_ p:V3)->V4 {matrix*V4(p-origin,1)}
  func point(_ p:V3)->V2? {
    let q=clip(p)
    if q.w<0.18{return nil}
    return (V2(q.x,-q.y)/q.w+1)*half
  }
  func mixParameter(_ p:V3,_ q:V3,_ u:Float)->Float {
    let w0=clip(p).w,w1=clip(q).w
    return u*w0/max(1e-6,(1-u)*w1+u*w0)
  }
}
enum Target:Equatable,Sendable {
  case node(Int),end(Int,Int),mid(Int),axis(Int)
}
struct Lock:Sendable {
  let target:Target
  let point:V3
  let distance:Float
  let direction:V2
}
/// All radii are in AppKit points, independent of Retina scale and world elevation.
struct Magnet {
  var lock:Lock?
  var candidates=[V3]()
  mutating func acquire(_ mouse:V2,projection:Projection,plan:Plan,network:Network,start:V2?,round:Bool=false)->Lock? {
    var best:Lock?,score=Float.infinity
    candidates.removeAll(keepingCapacity:true)
    func offer(_ point:V3,_ id:Target,_ dir:V2,_ radius:Float,_ rank:Float) {
      guard let screen=projection.point(point) else{return}
      let d=simd_distance(mouse,screen)
      let initial=start.map{distance($0,point.plane)<0.15} ?? false
      let sticky=id==lock?.target && !initial
      if d<90 && rank<30 && candidates.count<24 {candidates.append(point)}
      let range=initial ? 7 : radius+(sticky ? 10:0)
      guard d<range else{return}
      let cost=rank+d-(sticky ? 9:0)
      if cost<score {score=cost;best=Lock(target:id,point:point,distance:d,direction:dir)}
    }
    for (i,j) in network.junctions.enumerated() where !round || j.arms.count>=3 {
      offer(j.center,.node(i),j.arms.first?.outward ?? V2(1,0),round ? 40:21,0)
    }
    if !round {
      let matrix=projection.matrix
      let scale=length(V3(matrix[0].y,matrix[1].y,matrix[2].y))*projection.half.y
      for r in plan.roads {
        let p=network.design.alignment(r)
        if !r.ring {
          offer(p[0],.end(r.id,0),unit((p[1]-p[0]).plane),22,1)
          let i=p.count-1
          offer(p[i],.end(r.id,1),unit((p[i]-p[i-1]).plane),22,1)
          let j=i/2
          if i>4 {offer(p[j],.mid(r.id),unit((p[j+1]-p[j-1]).plane),11,13)}
        }
        func test(_ low:Int,_ high:Int) {
        var prev=projection.point(p[low])
        for i in low+1...high {
          let next=projection.point(p[i])
          defer{prev=next}
          guard let a=prev,let b=next else{continue}
          if anyOut(mouse,lower:simd_min(a,b)-29,upper:simd_max(a,b)+29){continue}
          let v=b-a
          let u=clamp(dot(mouse-a,v)/max(length_squared(v),1e-7),0,1)
          let t=projection.mixParameter(p[i-1],p[i],u)
          let q=lerp(p[i-1],p[i],t)
          offer(q,.axis(r.id),unit((p[i]-p[i-1]).plane),13,36)
        }
        }
        if let ranges=network.clusters[r.id] {
          for group in ranges where group.touches(mouse,projection,scale){test(group.from,group.to)}
        }else{test(0,p.count-1)}
      }
    }
    lock=best
    return best
  }
  func anyOut(_ p:V2,lower:V2,upper:V2)->Bool {
    p.x<lower.x || p.x>upper.x || p.y<lower.y || p.y>upper.y
  }
}

struct Preview:Sendable {
  var prepared:BufferedScene?
  let world:Geometry
  let streets:StreetGraph?
  let hubAccess:HubAccess?
  let candidate:Plan
  let net:Network
  let vertices,planted:VertexSlab
  var obstacle:String?
  var bad:Bool {obstacle != nil}
  let price:Int64
  let removal:Bool
  let changed:Set<Int>
  let setbacks:RoadSetbacks
  let amendment:RoadAmendment?
  let paths:[[V3]]
  let survey:Survey
  init(city:City,next:Plan,base:Network,erase:Bool,cached:Geometry?=nil,amendment:RoadAmendment?=nil,engineering:EngineeredRoute?=nil,hub:InterchangeDraft?=nil)throws {
    let original=city.plan,land=city.land
    self.amendment=amendment
    let size=original.roads.count
    let append=cached != nil && next.roads.count>size && !erase && original.junctionSettings==next.junctionSettings &&
      next.roads.prefix(size).elementsEqual(original.roads)
    let net=try Network(next,land:land,appendingTo:append ? base:nil,retaining:size)
    price=amendment?.cost ?? next.cost(from:original,network:base)
    candidate=next;self.net=net;removal=erase
    var after=city
    after.plan=next
    amendment?.apply(to:&after.town)
    try after.surveyPorts(net)
    try Task.checkCancellation()
    let prior=Dictionary(uniqueKeysWithValues:original.roads.map{($0.id,$0)})
    let live=Dictionary(uniqueKeysWithValues:next.roads.map{($0.id,$0)})
    let ids=Set(prior.keys).union(live.keys).filter{ id in
      if let old=prior[id],let result=live[id],base.design.paths[id]==result.path,old.section==result.section {return false}
      return prior[id] != live[id]
    }
    changed=ids
    let upgrades = !erase && (amendment != nil || ids.contains{prior[$0] != nil && live[$0]?.section != prior[$0]?.section})
    var reflow=RoadSetbacks(city:city,next:net,prior:base,changed:ids,wider:upgrades)
    if !city.town.lots.isEmpty && (upgrades || erase) {
        let rebuilt=StreetGraph(next,net)
        streets=rebuilt
        if upgrades {reflow.fit(city,net,rebuilt)}
        reflow.apply(to:&after.town,reverse:false)
        after.town.connect(rebuilt)
    }else {streets=hub==nil ? nil:StreetGraph(next,net)}
    if let hub,let streets {
        hubAccess=try HubAccess(hub,plan:next,graph:streets,rules:city.town.rules)
    }else{hubAccess=nil}
    setbacks=reflow
    world=try Geometry(after,net:net,reusing:streets==nil ? cached:nil)
    try Task.checkCancellation()
    let graph=erase ? base:net
    let all=(erase ? original:next).roads
    let chosen=amendment?.installed ?? ids
    let roads=all.filter{chosen.contains($0.id)}
    var painted=chosen
    if !erase && amendment==nil {
      for id in Set(net.design.paths.keys).union(base.design.paths.keys)
      where net.design.paths[id] != base.design.paths[id] {painted.insert(id)}
    }
    let partial=Plan(roads:all.filter{painted.contains($0.id)},nextID:next.nextID)
    let mesh=try Self.roadMesh(land,partial,graph,painted)
    vertices=mesh.verts;planted=mesh.forest
    paths=erase && amendment != nil ? amendment!.removed:roads.map{graph.fitted($0)}
    var stats=Survey()
    if erase,amendment != nil {
      for path in paths {stats.meters+=Survey(path).meters}
    }
    for (road,p) in zip(roads,paths) {
      if !erase {stats.civil.include(road,p,land)}
      let s=Survey(p)
      stats.meters+=s.meters;stats.grade=max(stats.grade,s.grade);stats.radius=min(stats.radius,s.radius)
    }
    for crossing in net.crossings where ids.contains(crossing.top) || ids.contains(crossing.bottom) {
      stats.clearance=min(stats.clearance,crossing.clearance)
      if crossing.clearance<crossing.required && !base.crossings.contains(where:{
        $0.top==crossing.top && $0.bottom==crossing.bottom && $0.clearance<=crossing.clearance+0.01
      }){stats.unsafe=true}
    }
    obstacle=stats.unsafe ? "unsafe":(!erase && net.newFold(over:base) ? "tightBend":nil)
    if !stats.civil.dryDeck && !erase && roads.contains(where:{$0.id>=original.nextID}) {obstacle="lowApproach"}
    if engineering != nil || hub != nil {
      if net.unsupported.contains(where:{a in !base.unsupported.contains{distance_squared(a,$0)<1}}) {
        obstacle="hubUnseated"
      }
      if let profile=engineering,let road=live[original.nextID] {
        let axis=Chainage(road.path)
        let ties=profile.stakes.filter{$0.host != nil}
        for j in net.byRoad[road.id] ?? [] {
          let node=net.junctions[j]
          if node.rampTies != nil || ties.contains(where:{distance_squared($0.point,node.center)<16}) {continue}
          let station=axis.closest(node.center.plane)
          let i=axis.index(station)
          if road.span(at:i) != nil {obstacle="stakeConflict"}
        }
      }
    }
    survey=stats
  }
  private static func roadMesh(_ land:Land,_ plan:Plan,_ net:Network,_ ids:Set<Int>)throws->Geometry {
    try Geometry(City(land:land,plan:plan),net:net,preview:ids)
  }
}
