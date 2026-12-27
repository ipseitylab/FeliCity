import Testing
import Foundation
import simd
import struct FelicityContracts.Catalog
@testable import Felicity

private let fixtures=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
@Test func contentImport()throws {
  var c=try City.start(sample:true)
  for name in ["Beacon.gltf","Beacon.usda"]{
    let data=try AssetAdapter.ingest(fixtures.appendingPathComponent(name))
    #expect(data.count==216)
    c.art.append(data)
    c.decor.names.append(name)
    c.decor.sites.append(ObjectSite(kind:.customModel,point:[Float(c.art.count)*10-220,-90],mesh:c.art.count-1))
    print("Asset API | \(name) | \(data.count/36) triangles")
  }
  let bp=try Drawing.load(Data(contentsOf:fixtures.appendingPathComponent("Garden.json")))
  c.decor.sites+=bp.run(at:[-125,-45],angle:0.7)
  #expect(throws:(any Error).self){try Drawing.load(Data(repeating:32,count:80000))}
  let file=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
  defer{try? FileManager.default.removeItem(at:file)}
  try WorldFile.write(c,to:file)
  let loaded=try WorldFile.read(file)
  #expect(loaded.art==c.art && loaded.decor.sites==c.decor.sites)
  let geometry=try BuiltWorld(loaded).geometry
  #expect(!geometry.clipped && geometry.verts.count>12)
  #expect(loaded.cartography().contains("polyline"))
}
@Test func coverageAndHotReload()throws {
  var w=try Words()
  let keys=Tool.allCases.map(\.rawValue)+Use.allCases.map(\.rawValue)+TransitKind.allCases.map(\.rawValue)+Product.allCases.map(\.rawValue)+Precinct.allCases.map(\.rawValue)+Detail.allCases.map(\.rawValue)+Hazard.allCases.map(\.rawValue)
  for k in keys {#expect(!w.text(k,true).hasPrefix("["),"Missing translation \(k)")}
  var catalog=try Catalog(english:w.en,base:w.zh)
  try catalog.install(Data(contentsOf:fixtures.appendingPathComponent("Community.json")))
  w.overlay=catalog.overlay
  #expect(w.text("valley",true)=="海湾城")
  #expect(w.text("city",true)=="城市")
  print("Localization | \(w.en.messages.count) matched keys | \(w.overlay!.id) hot-loaded")
}
@Test func turnLaneAndCurb()throws {
  let land=Land(bed:Array(repeating:5,count:Land.count),water:Array(repeating:.zero,count:Land.count))
  var plan=Plan()
  try plan.make(.straight,[[-110,0],[110,0]],Section(),land)
  try plan.make(.straight,[[0,-120],[0,120]],Section(),land)
  plan.roads[0].section.corners=14
  plan.roads[0].section.laneControl=[2:LaneControl(limit:25,allowCars:true,allowFreight:false,destination:2)]
  let g=try Network(plan)
  let j=try #require(g.junctions.first)
  #expect(!j.links.contains{$0.from.road==1 && $0.from.lane==2 && $0.to.road==1})
  #expect(j.links.contains{$0.from.road==1 && $0.from.lane==2 && $0.to.road==2})
}
@Test @MainActor func offlineSound()throws {
  let s=try Soundscape(offline:true)
  try s.start();defer{s.stop()}
  let c=try City.start(sample:true)
  s.focus(c,gain:0.65)
  let value=try s.renderPeak()
  #expect(value>0.001 && value<1)
  print("Offline ambience | 49152 stereo samples | peak \(value)")
}
