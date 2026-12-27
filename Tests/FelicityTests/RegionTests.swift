import Foundation
import simd
import MetalKit
import Testing
@testable import Felicity

@Test func surveyAndBounds()throws{
    let ocean=V2(15950,6100)
    let map=Land.valley()
    #expect(map.h(ocean)<0 && map.depth(ocean)>0)
    #expect(RegionalGrid.survey.count==4097*4097)
    let end=V2(-3700,-3670)
    #expect(map.territory.allows(end))
    var plan=Plan()
    try plan.make(.straight,[end,end+V2(50,0)],Section(),map)
    let net=try Network(plan,land:map)
    let c=City(land:map,plan:plan)
    let built=try Geometry(c,net:net)
    #expect(!built.floor.region.detail.isEmpty)
    #expect(abs(built.floor.height(end)-plan.roads[0].path[0].y)<1)
    try plan.make(.straight,[end,[-350,0]],Section(),map)
    #expect(throws:(any Error).self){try plan.make(.straight,[end,[-16382,0]],Section(),map)}
}
@Test func regionalEarthworks()throws{
    var c=try City.start(sample:false)
    let start=V2(-4352,-3072),finish=start+V2(151,0)
    let initial=c.land.h(start),original=c.land
    let active=c.land.bed
    c.land.paint(.raise,from:start,to:finish,radius:28,strength:5)
    #expect(c.land.bed==active)
    #expect(abs(c.land.h(start)-initial-5)<0.05)
    let left=c.land.h(start-V2(0.01,0)),right=c.land.h(start+V2(0.01,0))
    #expect(abs(left-right)<0.01)
    #expect(c.land.region.detail.count>=4)
    var history=History()
    try history.push(Edit(original,c.land))
    history.move(&c,undo:true);#expect(c.land.region.detail.isEmpty)
    history.move(&c,undo:false);#expect(abs(c.land.h(start)-initial-5)<0.05)
    c.land.paint(.flood,from:start,to:start,radius:21,strength:3)
    let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
    defer{try? FileManager.default.removeItem(at:url)}
    try WorldFile.write(c,to:url)
    let loaded=try WorldFile.read(url)
    #expect(loaded.land.territory==c.land.territory)
    #expect(loaded.land.region.detail==c.land.region.detail)
    #expect(loaded.land.outerWater.blocks==c.land.outerWater.blocks)
}
@Test func hydraulicTileHandoff()async throws{
    guard let d=MTLCreateSystemDefaultDevice() else{throw TestFailure.noGPU}
    let s=try Solver(d)
    var land=Land.valley()
    let p=V2(-4352,-3463)
    land.paint(.flood,from:p-V2(9,0),to:p-V2(9,0),radius:13,strength:8)
    let terrain=GroundSurface(land)
    let key=RegionalGrid.page(p+V2(2,0))
    let before=land.outerWater.volume
    let result=try await s.stepOuter(terrain,land.outerWater,steps:25)
    let after=result.volume
    let water=try #require(result.blocks[key])
    #expect(water.contains{$0.x>0.001})
    #expect(before>0 && abs(after-before)/before<0.00001)
    #expect(result.blocks.values.allSatisfy{$0.allSatisfy{$0.x.isFinite && $0.x>=0}})
    print("8 m regional stencil \(result.blocks.count) pages | volume \(before) -> \(after)")
}
@Test func regionalWaterReuse()async throws{
    guard let d=MTLCreateSystemDefaultDevice() else{throw TestFailure.noGPU}
    let solver=try Solver(d),floor=GroundSurface(Land.valley())
    let key=RegionalGrid.page(V2(-4352,-3463)),cell=16*RegionalWater.n+16
    let dry=[V4](repeating:.zero,count:RegionalWater.count)
    var source=RegionalWater()
    source.blocks[key-1]=dry
    source.blocks[key]=dry
    source.blocks[key]![cell]=V4(8,0,0,0)

    let first=try await solver.stepOuter(floor,source,steps:1)
    let second=try await solver.stepOuter(floor,first,steps:1)
    let together=try await solver.stepOuter(floor,source,steps:2)
    #expect(second.blocks==together.blocks)
    #expect(first.blocks[key]![cell].x<8)
    #expect(source.blocks[key]![cell].x==8)

    // The same page becomes a deep, closed pit and then reverts to its
    // original survey. Neither direction may reuse a stale elevation tile.
    var edited=floor
    var bed=[Float](repeating:220,count:RegionalGrid.cells)
    bed[66*RegionalGrid.stride+66] = -60
    edited.region.detail[key]=bed
    let trapped=try await solver.stepOuter(edited,source,steps:1)
    #expect(trapped.blocks==source.blocks)
    let restored=try await solver.stepOuter(floor,source,steps:1)
    #expect(restored.blocks==first.blocks)

    // Reorder the wet page within a pool of unchanged capacity.
    source.blocks[key-1]=nil
    source.blocks[key+1]=dry
    let shifted=try await solver.stepOuter(floor,source,steps:1)
    #expect(shifted.blocks[key]==first.blocks[key])
    #expect(shifted.blocks[key+1]==dry)
    source.blocks[key]=[]
    await #expect(throws:(any Error).self){_ = try await solver.stepOuter(floor,source,steps:1)}
}
private enum TestFailure:Error {case noGPU}
@Test func regionalPageRetention()throws{
    guard let d=MTLCreateSystemDefaultDevice() else{throw TestFailure.noGPU}
    let cache=try MapPageCache(d,pages:2,bytes:4)
    let words=[UInt32](repeating:1,count:1)
    cache.begin(clear:true)
    #expect(cache.use(1,words)==0);#expect(cache.use(2,words)==1)
    #expect(cache.use(3,words) == -1)
    cache.begin(clear:false)
    #expect(cache.use(2,words)==1);#expect(cache.use(3,words)==0)
    #expect(cache.evictions==1 && cache.count==2 && cache.uploaded==4)
}
@Test func unrestrictedConstructionAndAtlas()throws{
    var city=try City.start(sample:false)
    let a=V2(-2900,220),b=V2(-560,250)
    for k in 0..<Territory.tiles {#expect(city.land.territory.allows(Territory.center(k)))}
    #expect(city.land.territory.owns(from:a,to:b,margin:18))
    #expect(!city.land.territory.owns(from:a,to:[16380,0],margin:18))
    #expect(!city.land.territory.allows([.infinity,0]))
    let land=city.land
    city.land.paint(.raise,from:a,to:a,radius:30,strength:2)
    #expect(Edit(land,city.land).earthworksCost(land.bed)>1000)
    let picture=try #require(ReliefMap.make(city.land,side:256))
    #expect(picture.width==256 && picture.height==256)
}
