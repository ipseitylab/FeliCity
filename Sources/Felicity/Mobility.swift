import simd
import Foundation
import FelicityContracts

struct Control:Codable,Sendable,Equatable {
  var speed:Int=50 {didSet{inheritsSpeed=nil}}
  // A control created only for tolls, lights or tidal operation follows the city template.
  // Older archives with a stored road speed retain it.
  var inheritsSpeed:Bool?
  var postedSpeed:Int? {inheritsSpeed==true ? nil:speed}
  var signal=false
  var darkCorridor:Bool?
  var toll=0
  var allowCars=true,allowTrucks=true
  var cycle=45
  var phaseOffset=0
  var reverse=false
  var directed:[Int:Int]?
  var blockedTurns:Set<Int>=[]
}
struct Move:Codable,Sendable {
  var route:[V3]
  var road:Int
  var distance:Float=0
  var rate:Float
  var kind:Int
  var length:Float
  var destination:Int
  var origin:Int
  var wait:Float=0
  var alignment=[Int]()
  var stops=Set<Int>()
  var stopMetres:[Float]?
  var model:VehicleModel?
  var look:FleetPaint?
  var operation:OperatingCurve?
  var power:PowerSource?
  var livery=0
  var line=0
  var cruise:Float=0
  var cursor=1
  var progress:Float=0
  var guide:Itinerary?
  var driver:DriverState?
  var highway:HighwayJourney?
  // Preserve the part of a moving step lost to rounding on long routes.
  // Optional for journeys saved before compensated integration.
  var distanceCarry:Float?
  var position:V3 {roadPosition}
  var dir:V2 {visualDirection}
  mutating func advance(_ dt:Float,stopAt:Int?=nil)->Bool {
    let step=dt*rate
    // A sub-ULP remainder at a stop line used to advance the mesh every
    // tick while the route station never changed. A stationary queue
    // could then slide metres into its own intersection.
    guard step>0,distance+step>distance else{return false}
    let adjusted=step+(distanceCarry ?? 0)
    let target=distance+adjusted
    var remaining=target-distance
    let carry=adjusted-remaining
    distanceCarry=carry==0 ? nil:carry
    while remaining>0 {
      let len=simd_distance(route[cursor],route[cursor-1])
      let next=len*(1-progress)
      if remaining<next {
        progress=min(1,progress+remaining/len);distance=target;return false
      }
      if cursor+1>=route.count{distance+=next;progress=1;distanceCarry=nil;return true}
      remaining-=next;distance+=next;cursor+=1;progress=0
      if let stopAt,cursor>stopAt {distanceCarry=nil;return false}
    }
    distance=target
    return false
  }
}
struct Journey:Sendable {
  var points:[V3]
  var roads:[Int]
  var seconds:Float
  var segments:[Int]=[]
  var stops=Set<Int>()
  var guide:Itinerary?
  // Used when joining service legs. The resulting turn geometry is persisted.
  var stock:VehicleModel?
}
/// Routing keys include the alignment's local station so stacked crossings are disjoint.
struct StreetGraph:Sendable {
  struct Arc:Sendable {let target:Int;let meters:Float;let direction:Int;let junction:Bool}
  struct Node:Sendable {let xyz:V3;let road:Int;let index:Int;let normal:V2}
  var mobility=MobilityIndex()
  var ordinances=PolicyCache()
  var carriers=CarrierIndex()
  var routing=RoutingGrid()
  var emissions=[RoadEmission]()
  var lanes=LaneTopology()
  var blends=[Int:SectionBlend]()
  var walkways=FootNetwork()
  var curbs=ParkingIndex()
  var cameraPosts=[PatrolPoint]()
  // Unmodified longitudinal datum for site foundations. A new junction
  // can flatten the public surface without moving an existing driveway.
  var surveyY=[Float]()
  var nodes=[Node]()
  var adjacency=[[Arc]]()
  var first=[Int:Int]()
  var size=[Int:Int]()
  var component=[Int:Int]()
  var styles=[Int:Section]()
  var structures=Set<Int>()
  var junctions=Set<Int>()
  var bounds=[Int:(V2,V2)]()
  var roadGates=Set<Int>()
  var regionalRoads=Set<Int>()
  init(_ plan:Plan,_ net:Network) {
    for r in plan.roads {
      let start=nodes.count
      first[r.id]=start;size[r.id]=r.path.count;styles[r.id]=r.section
      if r.regionMaintained {regionalRoads.insert(r.id)}
      if r.isGate(tail:false) {roadGates.insert(start)}
      if r.isGate(tail:true) {roadGates.insert(start+r.path.count-1)}
      if let works=r.works {
        for span in works {structures.formUnion((start+span.start)...(start+span.end))}
      }else if r.section.profile == .bridge {structures.formUnion(start..<(start+r.path.count))}
      surveyY.append(contentsOf:r.path.map(\.y))
      let path=net.fitted(r),xy=path.map(\.plane)
      let frames=net.normals(r,xy)
      var low=xy[0],high=low
      for i in path.indices {
        low=simd_min(low,xy[i]);high=simd_max(high,xy[i])
        nodes.append(Node(xyz:path[i],road:r.id,index:i,normal:frames[i]))
        adjacency.append([])
        if i>0 {
          let a=start+i-1,b=a+1
          let d=distance(path[i-1],path[i])
          adjacency[a].append(Arc(target:b,meters:d,direction:1,junction:false))
          adjacency[b].append(Arc(target:a,meters:d,direction:-1,junction:false))
        }
      }
      bounds[r.id]=(low,high)
      let mask:Float=r.section.barrier ? 0.68:r.section.trees ? 0.085:0
      let speed:Float=r.section.kind == .freeway ? 2.8:r.section.kind == .avenue ? 1.25:0.86
      var accumulated:Float=0
      for i in 1..<path.count {
        accumulated+=distance(path[i-1],path[i])
        if accumulated>=44 || i==path.count-1 {
          emissions.append(RoadEmission(road:r.id,at:path[i].plane,attenuation:mask,meters:accumulated,designSpeed:speed))
          accumulated=0
        }
      }
      if r.ring {
        let b=nodes.count-1
        adjacency[b].append(Arc(target:start,meters:0.02,direction:1,junction:false))
        adjacency[start].append(Arc(target:b,meters:0.02,direction:-1,junction:false))
      }
    }
    var grid=[Int:Set<Int>]()
    for j in net.junctions {
      for a in j.arms {
        guard let key=first[a.road],let n=size[a.road] else{continue}
        let i=key+clamp(Int(a.pos.rounded()),0,n-1)
        junctions.insert(i)
        for b in j.arms where b.road != a.road {
          guard let to=first[b.road],let count=size[b.road] else{continue}
          let k=to+clamp(Int(b.pos.rounded()),0,count-1)
          if !adjacency[i].contains(where:{$0.target==k}) {
            adjacency[i].append(Arc(target:k,meters:max(0.05,distance(nodes[i].xyz,nodes[k].xyz)),direction:0,junction:true))
          }
          grid[a.road,default:[]].insert(b.road)
        }
      }
    }
    lanes=LaneTopology(plan,network:net,base:self)
    for r in plan.roads {
      let sections=(net.byRoad[r.id] ?? []).map{net.junctions[$0]}
      guard sections.contains(where:{$0.continuous || $0.rampTies != nil}),let base=first[r.id] else{continue}
      let blend=SectionBlend(r,sections,station:Array(lanes.station[base..<base+r.path.count]))
      if blend.active {blends[r.id]=blend}
    }
    walkways=FootNetwork(self)
    curbs=ParkingIndex(curbs:self,plan:plan,network:net)
    cameraPosts=PatrolPoint.survey(self)
    routing=RoutingGrid(self)
    for id in first.keys.sorted() where component[id]==nil {
      var open=[id]
      while let p=open.popLast() {
        if component[p] != nil {continue}
        component[p]=id;open.append(contentsOf:grid[p] ?? [])
      }
    }
  }
  func address(_ lot:Lot)->Int? {
    guard let key=first[lot.road],let n=size[lot.road] else{return nil}
    return key+clamp(lot.index,0,n-1)
  }
  func closest(_ p:V2,limit:Float=64,frontage:Bool=false)->Int?{
    // Clip the existing 700-cell search before narrowing to an integer.
    // Even that search cannot reach the map from beyond this margin.
    let maximum:Float=700*48
    guard limit>=0,limit.isFinite,abs(p.x)<=WorldScale.half+maximum,
          abs(p.y)<=WorldScale.half+maximum else{return nil}
    let key=LaneTopology.key(p),reach=max(1,Int(ceil(min(limit,maximum)/48)))
    var result:Int?,best=limit*limit
    for y in -reach...reach {
      for x in -reach...reach {
        guard let list=lanes.coordinateIndex[key+x+y*4096] else{continue}
        for i in list where !frontage || !structures.contains(i) {
          let d=distance_squared(nodes[i].xyz.plane,p)
          if d<best || (d==best && i<(result ?? Int.max)){result=i;best=d}
        }
      }
    }
    return result
  }
  func route(_ from:Int,_ to:Int,control:[Int:Control]=[:],usage:[Int:Int]=[:],truck:Bool=false,walk:Bool=false,transit:Bool=false,wear:[Int:Float]=[:],closures:Set<Int>=[],rail:Bool=false,bike:Bool=false)->Journey? {
    if !walk || bike {
      let user:RoadUser=bike ? .cyclist:rail ? .train:transit ? .publicBus:truck ? .freightTruck:.privateCar
      let result=drive(from,to,profile:TravelProfile(user:user),control:control,usage:usage,wear:wear,closures:closures)
      if result != nil || !bike {return result}
    }
    return footpath(from,to,rules:control,cycle:bike,closures:closures)
  }
}
extension Section {
  func offsetSafe(_ i:Int?)->Float {i.map{offset($0)} ?? 0}
}
