import Metal
import FelicityContracts

/// Every page at a given resolution shares a topology. The 16-cell grid starts
/// at byte zero so indirect valley draws can use the buffer without another offset.
struct TerrainGrid {
    let indices:MTLBuffer
    private let starts:[Int]

    init(_ device:MTLDevice)throws {
        let sizes=[16,2,4,8,32,64,128]
        let count=sizes.reduce(0){$0+6*($1*$1+4*$1)}
        guard let buffer=device.makeBuffer(length:count*MemoryLayout<UInt16>.stride,options:.storageModeShared)
        else{throw Violation("capacity")}
        buffer.label="Terrain • shared page indices"
        let dst=buffer.contents().bindMemory(to:UInt16.self,capacity:count)
        var offsets=[Int](repeating:0,count:8)
        var cursor=0
        func quad(_ a:Int,_ b:Int,_ c:Int,_ d:Int) {
            dst[cursor]=UInt16(a);dst[cursor+1]=UInt16(b);dst[cursor+2]=UInt16(c)
            dst[cursor+3]=UInt16(b);dst[cursor+4]=UInt16(d);dst[cursor+5]=UInt16(c)
            cursor+=6
        }
        func skirt(_ a:Int,_ b:Int) {
            // Bit 15 marks the lower copy of an edge vertex. Even the largest
            // page uses only 129 × 129 distinct surface vertices.
            quad(a,b,a | 0x8000,b | 0x8000)
        }
        for n in sizes {
            offsets[n.trailingZeroBitCount]=cursor
            let side=n+1
            for y in 0..<n {
                for x in 0..<n {
                    let i=y*side+x
                    quad(i,i+1,i+side,i+side+1)
                }
            }
            // Keep the original edge order and winding. Only land and its
            // shadow need skirts to close cracks between adjacent levels.
            for row in [0,n*side] {
                for x in 0..<n {skirt(row+x,row+x+1)}
            }
            for column in [0,n] {
                for y in 0..<n {skirt(column+y*side,column+(y+1)*side)}
            }
        }
        assert(cursor==count)
        starts=offsets
        indices=buffer
    }

    func range(cells n:Int,skirts:Bool)->Range<Int> {
        precondition((2...128).contains(n) && n.nonzeroBitCount==1)
        let start=starts[n.trailingZeroBitCount]
        return start..<(start+6*(n*n+(skirts ? 4*n:0)))
    }
}
