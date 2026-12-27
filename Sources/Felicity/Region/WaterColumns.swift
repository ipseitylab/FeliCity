import Accelerate
import Darwin
import Foundation
import Metal
import FelicityContracts

/// The actor is the sole writer of new frames. Only a buffer whose last
/// simulation, archive, editor and Metal reader has gone away can return here.
/// There is no soft limit on *live* frames imposed by this recycler.
final class WaterPool:@unchecked Sendable {
    private let lock=NSLock()
    private var idle=[MTLBuffer]()
    private var maximum=3
    private let device:MTLDevice
    init(_ d:MTLDevice){device=d}
    var cached:Int {lock.withLock{idle.count}}
    func pressure(_ low:Bool){
        lock.withLock {
            maximum=low ? 0:3
            if low {idle.removeAll()}
        }
    }
    func checkout()throws->WaterColumns {
        var reused:MTLBuffer?
        while let candidate=lock.withLock({idle.popLast()}) {
            if candidate.setPurgeableState(.nonVolatile) != .empty {
                reused=candidate
                break
            }
        }
        guard let b=reused ?? device.makeBuffer(length:WaterColumns.bytes,options:.storageModeShared)
            else{throw Violation("capacity")}
        b.label="Water • shared 513² solver result"
        return WaterColumns(b,owner:self)
    }
    fileprivate func recycle(_ b:MTLBuffer) {
        lock.withLock {
            if idle.count<maximum {
                _=b.setPurgeableState(.volatile)
                idle.append(b)
            }
        }
    }
}

/// A fixed-size, copy-on-write array of depth, two fluxes and tracer.
/// Imported and sculpted fields are page aligned and can be wrapped without
/// a GPU upload. Solved fields use the output of the compute encoder directly.
struct WaterColumns:RandomAccessCollection,MutableCollection,Equatable,Sendable {
    static let bytes=Land.count*MemoryLayout<V4>.stride
    private final class Aligned:@unchecked Sendable {
        let pointer:UnsafeMutableRawPointer
        let length:Int
        init(){
            let page=Int(getpagesize())
            length=(WaterColumns.bytes+page-1)/page*page
            pointer=UnsafeMutableRawPointer.allocate(byteCount:length,alignment:page)
            memset(pointer.advanced(by:WaterColumns.bytes),0,length-WaterColumns.bytes)
        }
        deinit {pointer.deallocate()}
    }
    private final class Lease:@unchecked Sendable {
        let pointer:UnsafeMutablePointer<V4>
        private let lock=NSLock()
        private let allocation:Aligned?
        private weak var pool:WaterPool?
        private var view:MTLBuffer?
        init(host:Aligned){
            allocation=host
            pointer=host.pointer.bindMemory(to:V4.self,capacity:Land.count)
        }
        init(_ b:MTLBuffer,owner:WaterPool){
            allocation=nil;view=b;pool=owner
            pointer=b.contents().bindMemory(to:V4.self,capacity:Land.count)
        }
        func shared(_ device:MTLDevice)throws->MTLBuffer {
            try lock.withLock {
                if let view {
                    guard view.device.registryID==device.registryID else{throw Violation("gpu")}
                    return view
                }
                guard let host=allocation,let b=device.makeBuffer(bytesNoCopy:host.pointer,length:host.length,
                    options:.storageModeShared,deallocator:{[host] _,_ in withExtendedLifetime(host){}})
                else {throw Violation("capacity")}
                b.label="Water • mapped terrain field"
                view=b
                return b
            }
        }
        deinit {if let view {pool?.recycle(view)}}
    }
    private var lease:Lease
    let startIndex=0,endIndex=Land.count
    init(_ columns:[V4]) {
        precondition(columns.count==Land.count)
        lease=Lease(host:Aligned())
        columns.withUnsafeBufferPointer{lease.pointer.initialize(from:$0.baseAddress!,count:$0.count)}
    }
    init(repeating value:V4) {
        lease=Lease(host:Aligned())
        lease.pointer.initialize(repeating:value,count:Land.count)
    }
    fileprivate init(_ buffer:MTLBuffer,owner:WaterPool) {lease=Lease(buffer,owner:owner)}
    @inline(__always) private mutating func ensureUnique(){
        if !isKnownUniquelyReferenced(&lease){
            let new=Lease(host:Aligned())
            new.pointer.initialize(from:lease.pointer,count:Land.count)
            lease=new
        }
    }
    subscript(i:Int)->V4 {
        @inline(__always) get {
            precondition(UInt(bitPattern:i)<UInt(Land.count))
            return lease.pointer[i]
        }
        @inline(__always) _modify {
            precondition(UInt(bitPattern:i)<UInt(Land.count))
            ensureUnique()
            yield &lease.pointer[i]
        }
    }
    @inline(__always) func withValues<R>(_ body:(UnsafeBufferPointer<V4>)throws->R)rethrows->R{
        try withExtendedLifetime(lease){try body(.init(start:lease.pointer,count:Land.count))}
    }
    func withContiguousStorageIfAvailable<R>(_ body:(UnsafeBufferPointer<V4>)throws->R)rethrows->R? {
        try withValues(body)
    }
    func shared(_ device:MTLDevice,flight:MetalFlight?=nil)throws->MTLBuffer {
        flight?.keep(lease)
        return try lease.shared(device)
    }
    static func == (a:WaterColumns,b:WaterColumns)->Bool {
        a.lease===b.lease || a.withValues{left in b.withValues{right in left.elementsEqual(right)}}
    }
    func sharesStorage(with other:Self)->Bool {lease===other.lease}
    var maximumDepth:Float {
        withValues{columns in
            columns.baseAddress!.withMemoryRebound(to:Float.self,capacity:Land.count*4){p in
                var peak:Float=0
                vDSP_maxv(p,4,&peak,vDSP_Length(Land.count))
                return peak
            }
        }
    }
    func slice(_ index:Int,block:Int)->Data {
        withValues{columns in
            let start=index*block
            let p=UnsafeRawPointer(columns.baseAddress!).advanced(by:start)
            return Data(bytes:p,count:Swift.min(block,Self.bytes-start))
        }
    }
}
