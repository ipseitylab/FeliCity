import Foundation
import Testing
import Metal
import simd
@testable import Felicity

@Suite(.serialized)
struct WaterColumnTests {
    @Test func publishedFieldRemainsImmutableWhileEditedAndRendered()async throws {
        let d=try #require(MTLCreateSystemDefaultDevice())
        let solver=try Solver(d)
        var land=WatershedCheck.ground()
        let initial=land.water,cell=Land.index([-124,0])
        let original=try initial.shared(d)
        let samePointer=initial.withValues{UnsafeRawPointer($0.baseAddress!)==UnsafeRawPointer(original.contents())}
        #expect(samePointer)
        let state=try await solver.step(land.bed,land.water,steps:2)
        let b=try state.shared(d)
        #expect(b !== original)
        #expect(state.withValues{UnsafeRawPointer($0.baseAddress!)==UnsafeRawPointer(b.contents())})
        let old=state[cell]
        land.water=state
        #expect(land.water.sharesStorage(with:state))
        land.water[cell].z += 3
        #expect(land.water[cell].z==old.z+3 && state[cell]==old)
        #expect(!land.water.sharesStorage(with:state))
        let pinned=try MetalFlight(d)
        pinned.begin("Water • edit while in use")
        var visible=try await solver.step(land.bed,state,steps:1)
        let source=try visible.shared(d,flight:pinned)
        let saved=source.contents().assumingMemoryBound(to:V4.self)[cell]
        visible[cell].x=102.5
        #expect(source.contents().assumingMemoryBound(to:V4.self)[cell]==saved)
        #expect(visible.maximumDepth==102.5)
        let receipt=MetalReadback()
        let q=try #require(d.makeMTL4CommandQueue())
        try pinned.submit(to:q){receipt.finish($0)}
        try receipt.wait()
        #expect(initial[cell]==original.contents().assumingMemoryBound(to:V4.self)[cell])
    }
    @Test func leasedFramesAreBoundedAndDeterministicAcrossSubstepGroups()async throws {
        let d=try #require(MTLCreateSystemDefaultDevice())
        let solver=try Solver(d)
        var land=Land(bed:Array(repeating:1,count:Land.count),water:Array(repeating:.zero,count:Land.count))
        land.paint(.flood,from:[-30,18],to:[30,21],radius:45,strength:76)
        let start=land.water,maxDepth=start.withValues{$0.reduce(Float.zero){max($0,$1.x)}}
        #expect(maxDepth==start.maximumDepth)
        let direct=try await solver.step(land.bed,start,steps:25)
        let first=try await solver.step(land.bed,start,steps:12)
        let split=try await solver.step(land.bed,first,steps:13)
        #expect(direct==split)
        var recent=[WaterColumns]()
        for i in 0..<12 {
            let input=recent.last ?? direct
            let next=try await solver.step(land.bed,input,steps:1)
            #expect(!recent.contains{$0.sharesStorage(with:next)})
            if i>4 {recent.removeFirst()}
            recent.append(next)
        }
        recent.removeAll()
        #expect(solver.pool.cached>0 && solver.pool.cached<=3)
        solver.pool.pressure(true)
        #expect(solver.pool.cached==0)
        solver.pool.pressure(false)
        land.water=direct
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(City(land:land,plan:Plan()),to:file)
        let restored=try WorldFile.read(file)
        #expect(restored.land.water==direct)
    }
}
