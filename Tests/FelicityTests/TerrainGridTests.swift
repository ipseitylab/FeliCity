import Metal
import simd
import Testing
@testable import Felicity

struct TerrainGridTests {
    @Test func backdropClosesAllFourCornersWithoutChangingSurveyKeys() {
        var pages=[SIMD4<Int32>]()
        for index in 0..<(128*128) {
            let axes=RegionalBackdrop.flags(index%128,RegionalBackdrop.extendX)
                | RegionalBackdrop.flags(index/128,RegionalBackdrop.extendZ)
            for liquid:Int32 in [0,RegionalBackdrop.water] {
                let descriptor=SIMD4(Int32(index)|liquid,32,13,22)
                RegionalBackdrop.append(descriptor,extending:axes,to:&pages)
            }
        }
        #expect(pages.count==130*130*2 && pages.count+512<=RegionalFrame.maxCommandEntries)
        #expect(Set(pages.map(\.x)).count==pages.count)
        #expect(pages.filter{$0.x & (3<<15)==(3<<15)}.count==8)
        #expect(pages.allSatisfy{$0.y==32 && $0.z==13 && $0.w==22})
        #expect(pages.filter{$0.x & (1<<14) != 0}.count==130*130)
    }

    @Test func visibilityWritesThreeDisjointInstanceLists()throws {
        let d=try #require(MTLCreateSystemDefaultDevice())
        let slot=try FrameSlot(d),flight=slot.flight
        let pipeline=try GPU.library(d).compute("compactSplit")
        let queue=try #require(d.makeMTL4CommandQueue())
        let vp=matrix_identity_float4x4
        let f=FrameData(vp:vp,previous:vp,light:vp,localLight:vp,
                        eyeTime:.zero,sun:.zero,size:V4(16,16,0,0),flags:.zero,season:.zero)
        let center=V4(0,0,0,0.1)
        var batches=[Batch(sphere:center,args:[0,384,0,0]),
                     Batch(sphere:V4(3,0,0,0.1),args:[384,384,0,0]),
                     Batch(sphere:center,args:[768,3,0,0])]
        for tile in UInt32(1)...1024 {
            batches.append(Batch(sphere:center,args:[0,1536,tile,0]))
            batches.append(Batch(sphere:center,args:[0,1536,tile+1024,1]))
        }
        let input=try #require(d.makeBuffer(length:batches.count*MemoryLayout<Batch>.stride,options:.storageModeShared))
        input.put(batches)
        let wet=try #require(d.makeBuffer(length:4096,options:.storageModeShared))
        wet.put((0..<1024).map{UInt32($0%2)})
        let ids=try #require(d.makeBuffer(length:slot.visibleBatches.length,options:.storageModeShared))
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r32Float,width:1,height:1,mipmapped:false)
        let depth=try #require(d.makeTexture(descriptor:desc))
        flight.begin("Cull partial mesh, ground and alternating wet tiles")
        let encoder=try flight.dispatch("Cull",pipeline,buffers:[input,ids,slot.range,wet],
                                        input:flight.cacheFrame(f),textures:[depth])
        encoder.dispatchThreads(threadsPerGrid:.init(width:batches.count,height:1,depth:1),
                                threadsPerThreadgroup:.init(width:64,height:1,depth:1))
        encoder.endEncoding()
        let receipt=MetalReadback()
        try flight.submit(to:queue){receipt.finish($0)}
        try receipt.wait()
        let entries=ids.contents().assumingMemoryBound(to:SIMD2<UInt32>.self)
        #expect((0..<1024).map{Int(entries[$0].x)}.sorted()==Array(0..<1024))
        #expect((1024..<1536).map{Int(entries[$0].x)}.sorted()==Array(stride(from:1,to:1024,by:2)))
        #expect(Set([entries[2048],entries[2049]])==Set([SIMD2<UInt32>(0,384),SIMD2<UInt32>(768,3)]))
        let args=slot.range.contents().assumingMemoryBound(to:UInt32.self)
        #expect(args[0]==384 && args[1]==2 && args[3]==2050)
        #expect(args[5]==1024 && args[8]==1 && args[13]==512 && args[16]==1025)
        let count=slot.resetDrawCounts()
        #expect(count.visible==1538 && count.wet)
        #expect(args[1]==0 && args[5]==0 && args[13]==0)
    }

    @Test func sharedIndicesPreserveEveryPageTriangle()throws {
        let device=try #require(MTLCreateSystemDefaultDevice())
        let grid=try TerrainGrid(device)
        #expect(grid.indices.storageMode == .shared)
        #expect(grid.range(cells:16,skirts:false)==(0..<1536))
        let indices=grid.indices.contents().assumingMemoryBound(to:UInt16.self)
        let count=grid.indices.length/MemoryLayout<UInt16>.stride
        var ranges=[Range<Int>]()
        for n in [128,64,32,16,8,4,2] {
            let land=grid.range(cells:n,skirts:true)
            let water=grid.range(cells:n,skirts:false)
            try #require(land.lowerBound>=0 && land.upperBound<=count)
            #expect(land.count==6*(n*n+4*n))
            #expect(water==land.prefix(6*n*n))
            #expect(land.lowerBound.isMultiple(of:2))
            #expect(!ranges.contains{land.overlaps($0)})
            ranges.append(land)

            // Reference the former vertex_id expansion independently of the
            // index builder, including the four downward-facing edge strips.
            let corners=[(0,0),(1,0),(0,1),(1,0),(1,1),(0,1)]
            let mismatch=land.first { offset in
                let id=offset-land.lowerBound
                let cell=id/6
                let (dx,dy)=corners[id%6]
                let x,y,drop:Int
                if cell<n*n {
                    x=cell%n+dx
                    y=cell/n+dy
                    drop=0
                }else{
                    let edge=(cell-n*n)/n
                    let i=cell%n+dx
                    x=edge<2 ? i:(edge-2)*n
                    y=edge<2 ? edge*n:i
                    drop=dy
                }
                return Int(indices[offset]) != ((drop<<15) | (y*(n+1)+x))
            }
            #expect(mismatch==nil,"Unexpected vertex for \(n) × \(n) terrain")
        }
        #expect(ranges.reduce(0){$0+$1.count}==count)
    }
}
