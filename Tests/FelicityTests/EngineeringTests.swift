import Foundation
import MetalKit
import Testing
import simd
@testable import Felicity

private func plain(_ height:Float=0)->Land {
  Land(bed:Array(repeating:height,count:Land.count),water:Array(repeating:.zero,count:Land.count))
}
private func crossRoads(_ land:Land)throws->Plan{
  var p=Plan()
  try p.make(.straight,[[-120,0],[120,0]],Section(),land)
  try p.make(.straight,[[0,-120],[0,120]],.preset(.street),land)
  return p
}
@Test func laneTopology()throws {
  let land=plain(),p=try crossRoads(land)
  let graph=try Network(p)
  let j=try #require(graph.junctions.first)
  #expect(graph.junctions.count==1 && j.arms.count==4)
  #expect(j.links.count>=12 && graph.crossings.isEmpty)
  for link in j.links {
    let src=try #require(j.arms.first{$0.road==link.from.road && $0.along==link.from.along})
    let dst=try #require(j.arms.first{$0.road==link.to.road && $0.along==link.to.along})
    let v=link.points
    #expect(dot(unit((v[1]-v[0]).plane),-src.outward)>0.95)
    #expect(dot(unit((v.last!-v[v.count-2]).plane),dst.outward)>0.95)
    #expect(src.style.sign(link.from.lane) == -src.along)
    #expect(dst.style.sign(link.to.lane) == dst.along)
  }
}
@Test func replaceAndUndo()throws{
  let land=plain()
  var p=try crossRoads(land)
  let base=p
  var style=Section.preset(.freeway);style.lanes=5;style.way = .reverse
  style.barrier=true;style.lamps=true;style.median=false;style.walk=true;style.trees=true
  try p.make(.replace,[[-64,0]],style,land)
  #expect(p.roads[0].path==base.roads[0].path)
  #expect(p.roads[0].id==base.roads[0].id && p.roads[0].section==style)
  let j=try #require(Network(p).junctions.first)
  #expect(j.links.filter{$0.from.road==1}.allSatisfy{$0.from.along==1})
  var city=City(land:land,plan:p),h=History()
  try h.push(Edit(base,p))
  h.move(&city,undo:true)
  #expect(city.plan==base)
  h.move(&city,undo:false)
  #expect(city.plan==p)
}
@Test func roundaboutCutsAndReconnects()throws{
  let land=plain()
  var p=try crossRoads(land)
  try p.make(.roundabout,[[1,1]],.preset(.street),land,radius:26)
  let net=try Network(p)
  #expect(p.roads.count==5 && p.roads.last!.ring)
  #expect(net.junctions.count==4)
  #expect(net.junctions.allSatisfy{$0.arms.count==3 && !$0.links.isEmpty})
  #expect(p.roads.flatMap(\.path).allSatisfy{length($0.plane)>25.99})
}
@Test func gridAndCarriageways()throws{
  let land=plain()
  var p=Plan()
  try p.make(.grid,[[-190,-190],[195,190]],.preset(.street),land,grid:4,gridAngle:0.15)
  #expect(p.roads.count==10)
  #expect(try Network(p).junctions.count==25)
  var dual=Plan()
  try dual.make(.parallel,[[-200,0],[0,20],[190,-20]],Section(),land,gap:40)
  let a=dual.roads[0],b=dual.roads[1]
  #expect(a.group==b.group && a.section.way == .forward)
  #expect(zip(a.path,b.path.reversed()).allSatisfy{abs(distance($0,$1)-40)<0.001})
  #expect(dot(unit((a.path[1]-a.path[0]).plane),unit((b.path.last!-b.path[b.path.count-2]).plane)) < -0.999)
}
@Test func rampEndpointsAndCurvature()throws{
  let land=plain()
  var p=Plan(),st=Section.preset(.freeway);st.way = .forward
  try p.make(.straight,[[-300,-40],[300,-40]],st,land)
  try p.make(.straight,[[-300,40],[300,40]],st,land)
  try p.make(.ramp,[[-150,-40],[150,40]],.preset(.slip),land)
  let path=p.roads.last!.path
  #expect(dot(unit((path[1]-path[0]).plane),V2(1,0))>0.999)
  #expect(dot(unit((path.last!-path[path.count-2]).plane),V2(1,0))>0.999)
  #expect(Survey(path).radius>60)
  let network=try Network(p)
  #expect(network.junctions.count==2)
  #expect(network.junctions.flatMap(\.links).contains{$0.to.road==3})
  #expect(network.junctions.flatMap(\.links).contains{$0.from.road==3})
}
@Test func pierRelocationAndClearance()throws{
  let land=plain()
  var p=Plan(),style=Section.preset(.avenue)
  try p.make(.straight,[[0,-180],[0,180]],.preset(.rail),land)
  style.elevation=10;style.profile = .bridge
  try p.make(.straight,[[-125,0],[145,0]],style,land)
  let n=try Network(p,land:land)
  #expect(n.junctions.isEmpty && n.crossings.count==1)
  #expect(n.crossings.allSatisfy{$0.clearance>$0.required})
  #expect(!n.piers.isEmpty && n.piers.allSatisfy{abs($0.top.x)>6})
  #expect(n.piers.contains{$0.shift>0})
}
@Test func cutFillAndQuay()throws{
  let land=plain(5)
  var p=Plan(),style=Section.preset(.street)
  style.elevation = -4;style.profile = .grade
  try p.make(.straight,[[-100,-80],[100,-80]],style,land)
  style.elevation=3
  try p.make(.straight,[[-100,0],[100,0]],style,land)
  style.profile = .quay
  try p.make(.straight,[[-100,80],[100,80]],style,land)
  let world=try BuiltWorld(City(land:land,plan:p))
  #expect(world.geometry.fillLength>100 && world.geometry.wallLength>100 && world.geometry.quayLength>100)
  #expect(Land.sample(world.geometry.floor,[0,-80])<2)
  #expect(Land.sample(world.geometry.floor,[0,0])>7)
}
@Test func snapsIndependent()throws{
  let land=plain(),p=try crossRoads(land),net=try Network(p)
  func snap(_ at:V2,_ choices:Set<Snap>)->SnapResult {
    Surveyor.snap(at,from:[-35,35],enabled:choices,plan:p,net:net,land:land,tolerance:6)
  }
  #expect(snap([12,13],[]).p==V2(12,13))
  #expect(snap([12,13],[.grid]).p==V2(16,16))
  #expect(abs(distance([-35,35],snap([34,34],[.length]).p)-70)<0.001)
  #expect(snap([55,5],[.node]).p==V2(55,0))
  #expect(snap([150,4],[.extensionLine]).p==V2(150,0))
  #expect(snap([76,33],[.parallelAxis]).active.contains(.parallelAxis))
  #expect(snap([70,30],[.angle]).active.contains(.angle))
  #expect(snap([5,3],[.contour]).active.contains(.contour))
}
@Test func splineAndGrade()throws{
  let p=Alignment.spline([[-100,0],[0,38],[105,0],[183,97]])
  let i=try #require(p.firstIndex(of:[0,38]))
  #expect(dot(unit(p[i]-p[i-1]),unit(p[i+1]-p[i]))>0.98)
  let q=Alignment.quadratic([-50,0],[0,55],[50,0])
  #expect(q.map(\.y).max()!>27)
  #expect(Survey([V3(0,0,0),V3(100,10,0)]).grade==10)
}
@Test func cityRoundTripAndRecovery()throws{
  var city=try City.start(sample:true)
  city.land.paint(.lower,from:[0,0],to:[100,0],radius:15,strength:3)
  city.rig.marks.append(city.rig.camera);city.tick=178
  let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
  defer{try? FileManager.default.removeItem(at:dir)}
  let url=dir.appendingPathComponent("test.fel")
  try WorldFile.write(city,to:url)
  let result=try WorldFile.read(url)
  #expect(result.tick==178 && result.rig==city.rig && result.plan==city.plan)
  #expect(result.land.bed==city.land.bed && result.land.water==city.land.water)
  city.tick=179;try WorldFile.write(city,to:url)
  try Data([0,3]).write(to:url)
  let (old,recovered)=try WorldFile.recover(url)
  #expect(recovered && old.tick==178)
}
@Test func terrainDeltaAndLimits()throws{
  let original=plain()
  var city=City(land:original,plan:Plan())
  city.land.paint(.raise,from:[-50,0],to:[50,0],radius:15,strength:4)
  city.land.paint(.flood,from:[0,0],to:[15,0],radius:10,strength:3)
  let edit=Edit(original,city.land)
  var history=History(cap:edit.bytes)
  try history.push(edit);try history.push(edit)
  #expect(history.entries.count==1)
  history.move(&city,undo:true);#expect(city.land.bed==original.bed && city.land.water==original.water)
  history.move(&city,undo:false);#expect(city.land.volume>0 && city.land.h(.zero)>0)
}
@Test func cameraAndLocalization()throws{
  let w=try Words()
  #expect(w.en.messages.count==w.zh.messages.count)
  #expect(w.en.messages.count>=180)
  let grass=plain(),p=try crossRoads(grass)
  var rig=CameraRig()
  rig.marks=[Camera(),Camera(focus:[90,10,0])]
  rig.set(.rail,plan:p,land:grass);rig.update(3,plan:p,floor:grass.bed)
  #expect(abs(rig.camera.focus.x-12.5)<0.001)
  rig.set(.ride,plan:p,land:grass);let pos=rig.camera.focus;rig.update(1,plan:p,floor:grass.bed)
  #expect(distance(pos,rig.camera.focus)>14.9)
  rig.set(.walk,plan:p,land:grass)
  #expect(rig.camera.focus.y>=1.75)
}
@Test func metalSolvers()async throws{
  let device=try #require(MTLCreateSystemDefaultDevice())
  var results=[WaterColumns]()
  for _ in 0..<2 {
    let solver=try Solver(device)
    let start=plain()
    for brush in [Brush.lower,.raise,.level,.slope,.soften] {
      var expected=start
      expected.paint(brush,from:[-25,8],to:[110,0],radius:32,strength:2.5)
      let actual=try await solver.paint(start,brush:brush,a:[-25,8],b:[110,0],radius:32,strength:2.5)
      #expect(zip(actual.bed,expected.bed).allSatisfy{abs($0-$1)<0.0001})
    }
    var lake=start
    for i in lake.bed.indices {
      lake.bed[i]=Float(i%15)*0.25-2
      lake.water[i].x=max(0,-lake.bed[i])
    }
    let still=try await solver.step(lake.bed,lake.water,steps:5)
    #expect(still==lake.water)
    var burst=start
    burst.paint(.flood,from:.zero,to:.zero,radius:22,strength:6)
    let mass=burst.volume
    let initial=burst.water
    burst.water=try await solver.step(burst.bed,burst.water,steps:25)
    #expect(burst.water != initial)
    #expect(burst.water.allSatisfy{$0.x>=0 && $0.x.isFinite && $0.y.isFinite && $0.z.isFinite})
    #expect(abs(burst.volume-mass)/mass<0.00001)
    print("Metal 4.1 dam break | water m³ \(mass) -> \(burst.volume)")
    results.append(burst.water)
  }
  #expect(results[0]==results[1])
}
@Test func magneticSnapHysteresis()throws{
  let land=plain(),plan=try crossRoads(land),graph=try Network(plan)
  for range:Float in [75,300,850] {
    let camera=Camera(focus:V3(0,0,0),yaw:0,pitch:1.24,range:range)
    let lens=Projection(camera:camera,size:V2(1320,800))
    let q=try #require(lens.point(graph.junctions[0].center))
    var state=Magnet()
    let a=state.acquire(q+V2(15,0),projection:lens,plan:plan,network:graph,start:nil)
    #expect(a?.target == .node(0))
    let b=state.acquire(q+V2(27,0),projection:lens,plan:plan,network:graph,start:nil)
    #expect(b?.target == .node(0))
    let c=state.acquire(q+V2(36,0),projection:lens,plan:plan,network:graph,start:nil)
    #expect(c?.target != .node(0))
  }
}
@Test func crossSectionsAndConnectors()throws {
  var s=Section.preset(.street)
  s.customize()
  s.append(.bus,after:1);s.append(.nonMotor,after:2);s.append(.green,after:2)
  #expect(s.count==4 && s.valid)
  let original=s.parts!
  s.reorder(1,by:1);#expect(s.parts != original)
  s.remove(1);#expect(s.count==3)
  s.parts=[Strip(.sidewalk),Strip(.bus,direction:-1),Strip(.drive,direction:-1),Strip(.green),Strip(.drive),Strip(.nonMotor),Strip(.sidewalk)]
  let widths=s.layout
  #expect(abs(widths.first!.left+s.half)<0.0001)
  #expect(abs(widths.last!.right-s.half)<0.0001)
  #expect(zip(widths,widths.dropFirst()).allSatisfy{$0.right==$1.left})
  let land=plain()
  var p=Plan()
  try p.make(.straight,[[-120,0],[120,0]],s,land)
  try p.make(.straight,[[0,-120],[0,120]],s,land)
  let graph=try Network(p)
  let junction=try #require(graph.junctions.first)
  #expect(junction.links.contains{s.role($0.from.lane) == .nonMotor})
  #expect(junction.links.allSatisfy{s.role($0.from.lane)==s.role($0.to.lane)})
  let data=try JSONEncoder().encode(p)
  #expect(try JSONDecoder().decode(Plan.self,from:data)==p)
}
@Test func previewAndCommitAgree()throws{
  let land=plain(),base=Plan(),world=City(land:land,plan:base)
  let graph=try Network(base)
  var proposal=base,section=Section()
  section.customize();section.append(.nonMotor,after:1);section.append(.bus,after:2)
  try proposal.make(.arc,[[-160,-40],[0,44],[100,0]],section,land)
  let ghost=try Preview(city:world,next:proposal,base:graph,erase:false)
  let actual=try Geometry(City(land:land,plan:proposal),net:ghost.net)
  #expect(world.plan.roads.isEmpty && !ghost.vertices.isEmpty)
  #expect(ghost.world.verts==actual.verts)
  #expect(ghost.vertices.starts(with:actual.verts.drop(while:{$0.w == -126})))
  #expect(ghost.planted.elementsEqual(actual.forest.prefix(ghost.planted.count)))
  #expect(ghost.candidate==proposal)
}
@Test func snapClampedSpline()throws{
  let land=plain()
  var p=Plan()
  try p.make(.straight,[[-200,0],[0,0]],.preset(.street),land)
  try p.make(.spline,[[0,0],[80,35],[170,15],[232,30]],.preset(.street),land)
  let path=p.roads.last!.path
  #expect(unit((path[1]-path[0]).plane).x>0.998)
  #expect(try Network(p).junctions.count==1)
}
@Test @MainActor func editorWorkflow()async throws {
  let d=try #require(MTLCreateSystemDefaultDevice())
  let s=try Studio(d)
  let initial=s.city.plan
  let size=V2(1440,850)
  let projection=Projection(camera:s.city.rig.camera,size:size)
  let a=try #require(projection.point(V3(-305,9,25)))
  let b=try #require(projection.point(V3(-146,8,88)))
  s.pointer(a,size:size,bypass:true)
  s.click()
  #expect(s.anchors.count==1)
  let timer=ContinuousClock()
  let elapsed=timer.measure {
    for i in 0..<32 {
      s.pointer(b+V2(Float(i)/4,0),size:size,bypass:true)
    }
  }
  print("CAD | 32 candidate updates, sample valley | \(elapsed)")
  try await s.waitForEdits()
  let preview=try #require(s.draft.preview)
  #expect(!s.draft.awaitingPreview && s.pendingRoad==nil)
  #expect(s.city.plan==initial)
  #expect(preview.vertices.count>100)
  s.click();try await s.waitForEdits()
  #expect(s.city.plan==preview.candidate && s.city.plan != initial)
  s.move(true);try await s.waitForEdits();#expect(s.city.plan==initial)
  s.move(false);try await s.waitForEdits();#expect(s.city.plan==preview.candidate)
  let cn=s.text("custom");s.switchLanguage()
  #expect(s.text("custom") != cn && s.text("custom")=="Edit cross section")
  s.setPressure(.warning);#expect(s.low)
  s.setPressure(.critical);#expect(s.paused && s.low)
  s.setPressure(.normal);#expect(s.releaseLowAt>0)
}
@Test func blendedCornerIsTangentContinuous()throws{
  let land=plain()
  var p=Plan()
  try p.make(.straight,[[-120,0],[0,0]],Section(),land)
  try p.make(.straight,[[0,0],[0,120]],Section(),land)
  let n=try Network(p)
  let x=n.fitted(p.roads[0]),y=n.fitted(p.roads[1])
  #expect(distance(x.last!,y.first!)<0.01)
  #expect(dot(unit((x.last!-x[x.count-2]).plane),unit((y[1]-y[0]).plane))>0.98)
}

@Test func snappedArcRetainsBendAndBearings()throws {
  let land=plain(3)
  var plan=Plan()
  let style=Section.preset(.street)
  try plan.make(.straight,[[-286,0],[-158,0]],style,land)
  try plan.make(.straight,[[158,0],[286,0]],style,land)
  try plan.make(.arc,[[-158,0],[0,94],[158,0]],style,land,existing:Network(plan))
  let path=plan.roads[2].path
  let middle=path[path.count/2].plane
  #expect(abs(middle.y-47)<0.1)
  #expect(abs(unit((path[1]-path[0]).plane).y)<0.03)
  #expect(abs(unit((path.last!-path[path.count-2]).plane).y)<0.03)
  let net=try Network(plan,land:land)
  #expect(net.junctions.count==2)
  let graph=StreetGraph(plan,net)
  let trip=graph.drive(graph.first[1]!+2,graph.first[2]!+8,profile:TravelProfile())
  #expect(trip != nil)
}
