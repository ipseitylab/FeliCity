import Foundation
import Darwin
import Metal
import FelicityContracts

/// Immutable, page-aligned survey. Map generation is CPU-only. When a camera
/// needs the survey, Metal wraps those same pages and keeps their owner alive.
/// No Swift Array pointer escapes a buffer scope. New scenes never write here.
final class SurveyHeights:RandomAccessCollection,@unchecked Sendable {
    let startIndex=0,endIndex=RegionalGrid.count
    let byteCount:Int
    private let pointer:UnsafeMutablePointer<Float>
    private let lock=NSLock()
    private weak var view:MTLBuffer?
    init(fill:(UnsafeMutablePointer<Float>)->Void)throws {
        let page=Int(getpagesize()),length=RegionalGrid.count*MemoryLayout<Float>.stride
        byteCount=(length+page-1)/page*page
        let mapped=mmap(nil,byteCount,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0)
        guard mapped != MAP_FAILED,let raw=mapped else{throw Violation("capacity")}
        pointer=raw.bindMemory(to:Float.self,capacity:byteCount/4)
        fill(pointer)
    }
    deinit {munmap(UnsafeMutableRawPointer(pointer),byteCount)}
    @inline(__always) subscript(index:Int)->Float {
        precondition(UInt(bitPattern:index)<UInt(endIndex))
        return pointer[index]
    }
    @inline(__always) func withValues<Result>(_ body:(UnsafeBufferPointer<Float>)throws->Result)rethrows->Result {
        try withExtendedLifetime(self){try body(.init(start:pointer,count:endIndex))}
    }
    func shared(_ device:MTLDevice)throws->MTLBuffer {
        try lock.withLock {
            if let view,view.device.registryID==device.registryID{return view}
            guard let b=device.makeBuffer(bytesNoCopy:pointer,length:byteCount,options:.storageModeShared,
                                           deallocator:{[self] _,_ in withExtendedLifetime(self){}})
            else{throw Violation("capacity")}
            b.label="Survey • immutable shared 8 m datum"
            view=b
            return b
        }
    }
    func aliases(_ b:MTLBuffer)->Bool {
        b.contents()==UnsafeMutableRawPointer(pointer) && b.length==byteCount
    }
}

/// A 32×32 leaf covers 256 m. Each changed 8 m sample belongs to exactly one
/// leaf, including the 4097th row and column. Sorted source keys preserve the
/// tie break for overlapping 2 m paint blocks. Offset 0 means read the datum.
struct SurveyPatches {
    let storage:MTLBuffer
    let pages:Int
    let wet:[Bool]
    private static let side=129
    private static let header=1+side*side
    private static let cells=32*32
    static func headerIndex(_ x:Int,_ z:Int)->Int {1+(z>>5)*side+(x>>5)}
    static func cell(_ x:Int,_ z:Int)->Int {(z&31)*32+(x&31)}
    init(_ device:MTLDevice,sheet:SurveySheet,edits:[Int:[Float]])throws {
        var flood=sheet.submerged
        let keys=edits.keys.sorted()
        if keys.isEmpty {
            guard let zero=device.makeBuffer(length:16,options:.storageModeShared) else{throw Violation("capacity")}
            zero.contents().initializeMemory(as:UInt32.self,repeating:0,count:4)
            storage=zero;pages=0;wet=flood
            return
        }
        let width=RegionalGrid.width
        var offsets=[UInt32](repeating:0,count:Self.header)
        var count=0
        try sheet.heights.withValues { heights in
            for key in keys {
                guard (0..<16384).contains(key),let data=edits[key],data.count==RegionalGrid.cells else{throw Violation("invalidSurvey")}
                if !flood[key] && data.contains(where:{$0<0.01}) {flood[key]=true}
                let x0=(key%128)*32,z0=(key/128)*32
                // The four regions are the interior, its east and south edges,
                // and the single south-east corner. A page is allocated only if
                // any covered sample actually differs from the shared survey.
                for dz in 0...1 {for dx in 0...1 {
                    let i=Self.headerIndex(x0+32*dx,z0+32*dz)
                    if offsets[i] != 0 {continue}
                    let xl=32*dx,zl=32*dz
                    changed:for z in zl..<(32+dz) {
                        let off=(z0+z)*width+x0
                        for x in xl..<(32+dx) where data[4*(z*129+x)].bitPattern != heights[off+x].bitPattern {
                            offsets[i]=UInt32(Self.header+count*Self.cells)
                            count+=1;break changed
                        }
                    }
                }}
            }
        }
        let words=Self.header+count*Self.cells
        guard let b=device.makeBuffer(length:words*4,options:.storageModeShared) else{throw Violation("capacity")}
        b.label="Survey • sparse changes"
        let out=b.contents().bindMemory(to:UInt32.self,capacity:words)
        offsets[0]=UInt32(count)
        offsets.withUnsafeBufferPointer{out.initialize(from:$0.baseAddress!,count:$0.count)}
        sheet.heights.withValues { heights in
            let src=UnsafeRawPointer(heights.baseAddress!)
            for i in 1..<offsets.count where offsets[i] != 0 {
                let x=(i-1)%Self.side*32,z=(i-1)/Self.side*32
                let origin=Int(offsets[i])
                let cols=min(32,width-x)
                for row in 0..<min(32,width-z) {
                    let source=(z+row)*width+x
                    memcpy(out.advanced(by:origin+row*32),src.advanced(by:source*4),cols*4)
                }
            }
        }
        for key in keys {
            let block=edits[key]!,x0=key%128*32,z0=key/128*32
            for z in 0...32 {
                let row=z0+z
                for x in 0...32 {
                    let col=x0+x
                    let base=Int(offsets[Self.headerIndex(col,row)])
                    if base != 0 {out[base+Self.cell(col,row)]=block[(z*129+x)*4].bitPattern}
                }
            }
        }
        storage=b;pages=count;wet=flood
    }
    func sample(_ x:Int,_ z:Int,datum:SurveyHeights)->Float {
        precondition((0..<RegionalGrid.width).contains(x) && (0..<RegionalGrid.width).contains(z))
        let ptr=storage.contents().assumingMemoryBound(to:UInt32.self)
        let offset=pages>0 ? Int(ptr[Self.headerIndex(x,z)]):0
        return offset==0 ? datum[z*RegionalGrid.width+x]:Float(bitPattern:ptr[offset+Self.cell(x,z)])
    }
}
