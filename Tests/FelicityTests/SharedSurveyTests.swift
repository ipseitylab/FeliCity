import Foundation
import Testing
import Metal
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct SharedSurveyTests {
    @Test func wrapsAnImmutableSurveyAndRespectsOwnership()throws{
        let d=try #require(MTLCreateSystemDefaultDevice())
        weak var weakPlane:SurveyHeights?
        var buffer:MTLBuffer?
        try autoreleasepool{
            let h=try SurveyHeights {p in
                p.initialize(repeating:41.5625,count:RegionalGrid.count)
            }
            weakPlane=h
            let a=try h.shared(d),b=try h.shared(d)
            #expect(h.aliases(a) && a===b)
            #expect(Int(bitPattern:a.contents())%Int(getpagesize())==0)
            #expect(a.length%Int(getpagesize())==0 && a.length>=4*RegionalGrid.count)
            buffer=a
        }
        #expect(weakPlane != nil)
        #expect(buffer?.contents().assumingMemoryBound(to:Float.self)[RegionalGrid.count-1]==41.5625)
        buffer=nil
        // The GPU object, never the survey itself, holds the last strong
        // reference. Metal may recycle its wrapper on the next run loop.
    }
    @Test func editsAreSparseExactAndIsolatedAtBorders()throws{
        let device=try #require(MTLCreateSystemDefaultDevice())
        var land=Land.valley()
        let sheet=land.region.sheet
        let original=try sheet.heights.shared(device)
        let before=try SurveyPatches(device,sheet:sheet,edits:[:])
        #expect(before.pages==0 && before.storage.length==16)
        let points=[V2(-4352,-3072),V2(-16382,-16382),V2(16382,16382),V2(16381,-16380),V2(-16378,16381)]
        for p in points {land.paint(.raise,from:p,to:p,radius:29,strength:3.75)}
        var reference=[Int:Float]()
        for key in land.region.detail.keys.sorted() {
            let block=land.region.detail[key]!
            for z in 0...32 {for x in 0...32 {
                let col=key%128*32+x,row=key/128*32+z
                reference[row*4097+col]=block[(z*129+x)*4]
            }}
        }
        let patch=try SurveyPatches(device,sheet:sheet,edits:land.region.detail)
        #expect(patch.pages>0 && patch.storage.length<=512*1024)
        #expect(patch.sample(4096,4096,datum:sheet.heights) != sheet.heights.last)
        var correct=0,changed=0
        let baseline=original.contents().assumingMemoryBound(to:Float.self)
        for (index,expected) in reference {
            let x=index%4097,z=index/4097
            let value=patch.sample(x,z,datum:sheet.heights)
            if value.bitPattern==expected.bitPattern && before.sample(x,z,datum:sheet.heights)==baseline[index] {correct+=1}
            if value != baseline[index] {changed+=1}
        }
        #expect(changed>30 && correct==reference.count)
        #expect(try sheet.heights.shared(device)===original)
        print("Shared survey \(sheet.heights.byteCount) bytes • \(patch.pages) sparse leaves / \(patch.storage.length) bytes • \(correct) matched border and overlay samples")
    }
    @Test func noCrossTalkBetweenImportedAndGeneratedGrids()throws{
        let device=try #require(MTLCreateSystemDefaultDevice())
        let spec=MapManifest("qa.reuse",names:["en":"Shared"],form:.heightfield,heights:16,minimum:-8,maximum:140)
        let a=try SurveySheet(spec,raw:Array(repeating:0,count:256))
        let b=try SurveySheet(spec,raw:Array(repeating:65535,count:256))
        let aGPU=try a.heights.shared(device)
        let bGPU=try b.heights.shared(device)
        #expect(a.heights.aliases(aGPU) && !a.heights.aliases(bGPU) && b.heights.aliases(bGPU))
        #expect(a.heights[16000000] != b.heights[16000000])
        let c=try SurveySheet(SurveySheet.legacy.manifest)
        #expect(c.heights===SurveySheet.legacy.heights)
    }
}
extension SharedSurveyTests {
    @Test func framePageCacheGrowsWithoutEvictingInFlightViewsAndShrinks()throws{
        let d=try #require(MTLCreateSystemDefaultDevice())
        let cache=try MapPageCache(d,pages:144,bytes:RegionalGrid.cells*4)
        #expect(cache.storage.length<=4096)
        cache.begin(clear:false)
        for p in 0..<20 {
            let payload=Array(repeating:UInt32(p+10),count:RegionalGrid.cells)
            let used=cache.use(p,payload)
            #expect(used==p)
        }
        let snapshot=cache.storage
        let old=snapshot.contents().assumingMemoryBound(to:UInt32.self)
        #expect(cache.allocatedPages>=20 && cache.allocatedPages<=32)
        for i in 0..<20 {#expect(old[i*RegionalGrid.cells+RegionalGrid.cells-1]==UInt32(i+10))}
        for _ in 0..<68 {cache.begin(clear:false)}
        #expect(cache.storage.length<=4096 && cache.count==0)
        let first=cache.use(126,Array(repeating:UInt32(833),count:RegionalGrid.cells))
        #expect(first==0 && cache.storage !== snapshot && old[0]==10)
        #expect(cache.storage.contents().assumingMemoryBound(to:UInt32.self)[0]==833)
    }
}

@Test func sharedMeshKeepsPublishedVerticesImmutable()throws {
    let device=try #require(MTLCreateSystemDefaultDevice())
    let first=[V4(2,3,4,5),V4(-1,6,10,0)]
    let second=[V4](repeating:V4(3,4,12,65),count:4096)
    var mesh=VertexSlab()
    mesh.append(contentsOf:first)
    mesh.append(contentsOf:second)
    #expect(mesh.elementsEqual(first+second))
    let gpu=try mesh.shared(device)
    var preview=mesh
    #expect(try preview.shared(device)===gpu)
    preview[1].z=38
    preview.append(contentsOf:first)
    let revised=try preview.shared(device)
    #expect(revised !== gpu)
    #expect(gpu.contents().assumingMemoryBound(to:V4.self)[1]==first[1])
    #expect(revised.contents().assumingMemoryBound(to:V4.self)[1].z==38)
    #expect(mesh.count+2==preview.count)
    #expect(try mesh.shared(device)===gpu)
}
