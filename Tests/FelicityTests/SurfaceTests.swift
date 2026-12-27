import Foundation
import Metal
import Testing
@testable import Felicity

struct SurfaceTests {
    @Test func surveyJournal()throws{
        var c=try City.start(sample:false),log=History()
        let a=V2(1005,0),b=V2(1292,0)
        try c.coat(.cover(.asphalt),from:a,to:b,radius:21,history:&log)
        let pavement=c.land.region.surface
        #expect(pavement.pages.count==6)
        #expect(pavement.sample([1030,22])==0)
        try c.coat(.deposit(.ore,255),from:a,to:b,radius:10,history:&log)
        let both=c.land.region.surface
        #expect(both.sample([1024,0]) & 15 == Cover.asphalt.rawValue)
        #expect(both.productivity(.ore,at:b)==1.8)
        #expect(both.productivity(.oil,at:b)==1)
        #expect(both.productivity(.ore,at:[1200,20])==1)
        try c.coat(.cover(.natural),from:a,to:b,radius:21,history:&log)
        #expect(c.land.region.surface.sample(a)&15==0)
        #expect(c.land.region.surface.productivity(.ore,at:a)==1.8)
        #expect(log.move(&c,undo:true))
        #expect(c.land.region.surface==both)
        #expect(log.move(&c,undo:true))
        #expect(c.land.region.surface==pavement)
        #expect(log.move(&c,undo:false))
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        let saved=try WorldFile.read(url)
        #expect(saved.land.region.surface==both)
        let device=try #require(MTLCreateSystemDefaultDevice())
        let buffer=try both.upload(device)
        let bytes=buffer.contents().assumingMemoryBound(to:UInt32.self)
        for x in 980..<1320 {
            for y in [-10,0,23] {
                let i=(x+16384)/2,j=(y+16384)/2
                let off=Int(bytes[1+i/128+128*(j/128)])
                let value:UInt32=off==0 ? 0:bytes[off+i%128+128*(j%128)]
                #expect(both.sample([Float(x),Float(y)])==value)
            }
        }
    }
    @Test func importAlphaAndBoundaries()throws{
        var c=try City.start(sample:false),log=History()
        let image=try #require(Bundle.module.url(forResource:"concrete_pavement_diff_2k",withExtension:"jpg",subdirectory:"Resources/Materials"))
        let stamp=try DecalStamp(url:image)
        let p=V2(-16110,16110)
        try c.coat(.deposit(.aquifer,255),from:p,to:p,radius:110,history:&log)
        try c.coat(.decal(stamp,.pi/6),from:p,to:.zero,radius:110,history:&log)
        let s=c.land.region.surface
        #expect(s.wellFlow(at:p)==2)
        #expect(s.sample(p)>>28==15)
        #expect(s.sample(.zero)==0)
        #expect(s.pages.values.allSatisfy{$0.allSatisfy(SurfaceAtlas.valid)})
        try c.coat(.eraseDecal,from:p,to:p,radius:110,history:&log)
        #expect(c.land.region.surface.sample(p)>>16==0)
        #expect(c.land.region.surface.wellFlow(at:p)==2)
        #expect(!SurfaceAtlas.valid(15))
        #expect(!SurfaceAtlas.valid(0xf0000))
        #expect(!SurfaceAtlas.valid(127<<8))
        #expect(throws:(any Error).self){try c.coat(.cover(.sand),from:.zero,to:[16382,0],radius:15,history:&log)}
        #expect(c.land.region.surface.sample(.zero)==0)
        var small=History(cap:128)
        #expect(throws:(any Error).self){try c.coat(.cover(.concrete),from:.zero,to:.zero,radius:20,history:&small)}
        #expect(!small.canUndo && c.land.region.surface.sample(.zero)==0)
    }
}

@Test func extractionReadsPaintedDepositAndConservesGoods()throws {
    var city=try City.start(sample:false)
    try city.plan.make(.straight,[[-350,-160],[-350,160]],Section(),city.land)
    let graph=StreetGraph(city.plan,try Network(city.plan))
    let p=V2(-367,0)
    var mine=Lot(id:1,kind:.works,center:p,tangent:[0,1],road:1,index:5,district:0,born:-24)
    mine.reliability=1;mine.output = .ore;mine.workers=44;mine.level=3
    city.town.lots=[mine];city.town.nextID=2
    var history=History()
    try city.coat(.deposit(.ore,255),from:p,to:p,radius:20,history:&history)
    func run(_ surface:SurfaceAtlas)->Int {
        var t=city.town,book=CivicJournal()
        t.businesses(&book,graph:graph,individuals:true,surface:surface)
        #expect(t.exchange.stock(t.lots)==t.exchange.balance)
        #expect(t.exchange.posted?.residual==0)
        return t.lots[0].stock[.ore,default:0]
    }
    let baseline=run(SurfaceAtlas()),enriched=run(city.land.region.surface)
    #expect(baseline>0 && enriched>baseline)
    #expect(history.move(&city,undo:true))
    #expect(run(city.land.region.surface)==baseline)
}
