import Darwin
import simd
import Foundation
import Metal
import FelicityContracts

/// Page-aligned copy-on-write vertex array backed by anonymous mmap.
/// BufferedScene wraps the same pages zero-copy via makeBuffer(bytesNoCopy:)
/// instead of duplicating tens of megabytes into a second GPU buffer, and
/// munmap returns freed scenes to the OS immediately on deinit.
struct VertexSlab:RandomAccessCollection,MutableCollection,Equatable,Sendable {
    private static let pageBytes=Int(getpagesize())
    private static let pageElements=pageBytes/MemoryLayout<V4>.stride

    private final class Storage:@unchecked Sendable {
        static let empty=Storage()
        let raw:UnsafeMutableRawPointer?
        let pointer:UnsafeMutablePointer<V4>?
        let capacity:Int
        let capacityBytes:Int
        var count:Int=0
        private let lock=NSLock()
        var sealed:Bool
        private weak var view:MTLBuffer?

        private init() {
            raw=nil;pointer=nil;capacity=0;capacityBytes=0;sealed=true
        }
        init(capacity requested:Int) {
            let step=VertexSlab.pageElements
            let elems=Swift.max(step,((requested+step-1)/step)*step)
            let bytes=elems*MemoryLayout<V4>.stride
            let mapped=mmap(nil,bytes,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0)
            precondition(mapped != MAP_FAILED && mapped != nil,"VertexSlab allocation failed")
            raw=mapped
            pointer=mapped!.bindMemory(to:V4.self,capacity:elems)
            capacity=elems
            capacityBytes=bytes
            sealed=false
        }
        deinit {
            if let raw {munmap(raw,capacityBytes)}
        }
        func shared(_ device:MTLDevice)throws->MTLBuffer {
            if count==0 {
                guard let b=device.makeBuffer(length:32,options:.storageModeShared) else{throw Violation("capacity")}
                return b
            }
            return try lock.withLock {
                if let view,view.device.registryID==device.registryID {return view}
                guard let raw else{throw Violation("capacity")}
                let usedBytes=count*MemoryLayout<V4>.stride
                let page=VertexSlab.pageBytes
                let alignedBytes=((usedBytes+page-1)/page)*page
                if alignedBytes>usedBytes {
                    memset(raw.advanced(by:usedBytes),0,alignedBytes-usedBytes)
                }
                if capacityBytes>alignedBytes {
                    _=madvise(raw.advanced(by:alignedBytes),capacityBytes-alignedBytes,MADV_FREE)
                }
                guard let b=device.makeBuffer(bytesNoCopy:raw,length:alignedBytes,options:.storageModeShared,
                                              deallocator:{[self] _,_ in withExtendedLifetime(self){}})
                else{throw Violation("capacity")}
                sealed=true
                b.label="Geometry • shared vertices"
                view=b
                return b
            }
        }
    }

    private var storage:Storage = .empty
    var startIndex:Int {0}
    var endIndex:Int {storage.count}
    var count:Int {storage.count}
    var isEmpty:Bool {storage.count==0}

    subscript(index:Int)->V4 {
        @inline(__always) get {
            precondition(UInt(bitPattern:index)<UInt(storage.count))
            return withExtendedLifetime(storage){storage.pointer![index]}
        }
        @inline(__always) _modify {
            precondition(UInt(bitPattern:index)<UInt(storage.count))
            ensureUnique(minCapacity:storage.count)
            yield &storage.pointer![index]
        }
    }

    private mutating func ensureUnique(minCapacity:Int) {
        if isKnownUniquelyReferenced(&storage),!storage.sealed,minCapacity<=storage.capacity {
            return
        }
        let target:Int
        if minCapacity>storage.capacity {
            target=Swift.max(minCapacity,storage.capacity==0 ? Self.pageElements:storage.capacity*2)
        } else {
            target=Swift.max(minCapacity,storage.count)
        }
        let next=Storage(capacity:target)
        let n=storage.count
        if n>0,let src=storage.raw,let dst=next.raw {
            memcpy(dst,src,n*MemoryLayout<V4>.stride)
            next.count=n
        }
        storage=next
    }

    mutating func reserveCapacity(_ minimumCapacity:Int) {
        guard minimumCapacity>0 else{return}
        if isKnownUniquelyReferenced(&storage),!storage.sealed,minimumCapacity<=storage.capacity {
            return
        }
        let next=Storage(capacity:Swift.max(minimumCapacity,storage.count))
        let n=storage.count
        if n>0,let src=storage.raw,let dst=next.raw {
            memcpy(dst,src,n*MemoryLayout<V4>.stride)
            next.count=n
        }
        storage=next
    }

    @inline(__always) mutating func append(_ value:V4) {
        if isKnownUniquelyReferenced(&storage),!storage.sealed,storage.count<storage.capacity {
            storage.pointer![storage.count]=value
            storage.count+=1
            return
        }
        appendSlow(value)
    }

    @inline(never) private mutating func appendSlow(_ value:V4) {
        ensureUnique(minCapacity:storage.count+1)
        storage.pointer![storage.count]=value
        storage.count+=1
    }

    mutating func append(contentsOf values:[V4]) {
        guard !values.isEmpty else{return}
        replaceSubrange(count...,with:values)
    }

    mutating func append(contentsOf slice:Slice<VertexSlab>) {
        let add=slice.count
        guard add>0 else{return}
        let oldCount=storage.count
        let source=slice.base.storage
        ensureUnique(minCapacity:oldCount+add)
        withExtendedLifetime(source) {
            if let src=source.pointer,let dst=storage.pointer {
                memcpy(dst.advanced(by:oldCount),src.advanced(by:slice.startIndex),add*MemoryLayout<V4>.stride)
            }
        }
        storage.count=oldCount+add
    }

    mutating func replaceSubrange(_ subrange:PartialRangeFrom<Int>,with newElements:[V4]) {
        let start=subrange.lowerBound
        precondition(start>=0 && start<=storage.count)
        let newCount=start+newElements.count
        if newCount==0 {
            if isKnownUniquelyReferenced(&storage),!storage.sealed {storage.count=0}
            else {storage = .empty}
            return
        }
        ensureUnique(minCapacity:newCount)
        if !newElements.isEmpty,let dst=storage.pointer {
            newElements.withUnsafeBytes {src in
                if let base=src.baseAddress {
                    memcpy(dst.advanced(by:start),base,src.count)
                }
            }
        }
        storage.count=newCount
    }

    mutating func removeAll(keepingCapacity:Bool=false) {
        if keepingCapacity,isKnownUniquelyReferenced(&storage),!storage.sealed {
            storage.count=0
        } else {
            storage = .empty
        }
    }

    func withContiguousStorageIfAvailable<R>(_ body:(UnsafeBufferPointer<V4>)throws->R)rethrows->R? {
        try withExtendedLifetime(storage) {
            try body(UnsafeBufferPointer(start:storage.pointer,count:storage.count))
        }
    }

    func shared(_ device:MTLDevice)throws->MTLBuffer {
        try storage.shared(device)
    }

    static func == (lhs:VertexSlab,rhs:VertexSlab)->Bool {
        if lhs.storage===rhs.storage {return true}
        guard lhs.count==rhs.count else{return false}
        guard lhs.count>0 else{return true}
        return withExtendedLifetime((lhs.storage,rhs.storage)) {
            guard let lp=lhs.storage.pointer,let rp=rhs.storage.pointer else{return true}
            for i in 0..<lhs.count where lp[i] != rp[i] {return false}
            return true
        }
    }
}

/// An offset index into a single immutable set of contiguous arrays. The index
/// never holds another Geometry, so consecutive previews cannot form a chain.
struct MeshBoundary:Sendable {
    var vertex=0,tree=0,lamp=0
    var bands=0,spans=0,poles=0
    var wall:Float=0,quay:Float=0,fill:Float=0
}
struct MeshPiece:Sendable {
    var first,last:MeshBoundary
}
struct GeometryIndex:Sendable {
    var parcels=ParcelIndex()
    var estates=EstateIndex()
    var propertyPaths=[Int:[Plot]]()
    var foundation:GroundSurface?
    var properties=MeshBoundary()
    var roads=[Int:MeshPiece]()
    var nodes=[MeshPiece]()
    var plants:MeshPiece?
    var footprint=Set<Int>()
}
extension Geometry {
    var marker:MeshBoundary{
        MeshBoundary(vertex:verts.count,tree:forest.count,lamp:lamps.count,bands:cityMesh.profile.count,
                     spans:cityMesh.roadways.count,poles:cityMesh.lampPosts.count,
                     wall:wallLength,quay:quayLength,fill:fillLength)
    }
    mutating func copy(_ src:Geometry,_ chunk:MeshPiece)throws{
        let a=chunk.first,b=chunk.last
        guard verts.count+b.vertex-a.vertex<Self.limit else{throw Violation("capacity")}
        if a.vertex<b.vertex {verts.append(contentsOf:src.verts[a.vertex..<b.vertex])}
        if a.tree<b.tree {forest.append(contentsOf:src.forest[a.tree..<b.tree])}
        if a.lamp<b.lamp {lamps.append(contentsOf:src.lamps[a.lamp..<b.lamp])}
        let bias=cityMesh.profile.count-a.bands
        if a.bands<b.bands {cityMesh.profile.append(contentsOf:src.cityMesh.profile[a.bands..<b.bands])}
        if a.spans<b.spans {
            let start=cityMesh.roadways.count
            cityMesh.roadways.append(contentsOf:src.cityMesh.roadways[a.spans..<b.spans])
            if bias != 0 {
                for j in start..<cityMesh.roadways.count{
                    cityMesh.roadways[j].shape.x=UInt32(Int(cityMesh.roadways[j].shape.x)+bias)
                }
            }
        }
        if a.poles<b.poles{cityMesh.lampPosts.append(contentsOf:src.cityMesh.lampPosts[a.poles..<b.poles])}
        wallLength+=b.wall-a.wall;quayLength+=b.quay-a.quay;fillLength+=b.fill-a.fill
    }
    mutating func reuseProperties(_ previous:Geometry)throws {
        verts.reserveCapacity(min(Self.limit,previous.verts.count+20_000))
        forest.reserveCapacity(previous.forest.count+256)
        lamps.reserveCapacity(previous.lamps.count+128)
        cityMesh.roadways.reserveCapacity(previous.cityMesh.roadways.count+320)
        cityMesh.profile.reserveCapacity(previous.cityMesh.profile.count+160)
        cityMesh.lampPosts.reserveCapacity(previous.cityMesh.lampPosts.count+120)
        cache.estates=previous.cache.estates
        cache.estates.footways=previous.cache.propertyPaths
        cityMesh.stock=previous.cityMesh.stock
        cityMesh.library=previous.cityMesh.library
        try copy(previous,MeshPiece(first:MeshBoundary(),last:previous.cache.properties))
    }
}
