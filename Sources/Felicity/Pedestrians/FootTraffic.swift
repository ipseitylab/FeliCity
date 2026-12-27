import Foundation
import Metal
import simd
import FelicityContracts

/// Shared indexed rest meshes, plus one variable-length pose buffer per
/// in-flight frame. The shadow pass consumes exactly the same joints.
final class FootTraffic {
    let vertices,indices:MTLBuffer
    let meshes:[Range<Int>]
    struct Instance {
        let index:Int
        var actor:StreetActor?
        var fixed:Int = -1
        var mark:Int = -1
    }
    struct Stationary {
        let p:V3,d:V2,slope:Float,id:Int
        let mode:SmallVehicle
    }
    var groups=Array(repeating:[Instance](),count:StreetMesh.allCases.count*4)
    var stationary=[Stationary]()
    var visitors=[PlatformVisitor]()
    var paint=[BayTransform]()
    var batches=[CarBatch]()
    var count=0
    init(_ d:MTLDevice)throws {
        var model=PersonMesh(),spans=[Range<Int>]()
        for shape in StreetMesh.allCases {
            for lod in 0..<4 {
                let first=model.indices.count
                model.build(shape,level:lod)
                spans.append(first..<model.indices.count)
            }
        }
        guard let v=model.vertices.withUnsafeBytes({d.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)}),
              let i=model.indices.withUnsafeBytes({d.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared)})
              else{throw Violation("capacity")}
        vertices=v;indices=i;meshes=spans
        vertices.label="Street life · shared bind surfaces";indices.label="Street life · topology"
    }
    func clear() {
        for k in groups.indices where !groups[k].isEmpty {groups[k].removeAll(keepingCapacity:true)}
        stationary.removeAll(keepingCapacity:true)
        visitors.removeAll(keepingCapacity:true)
        paint.removeAll(keepingCapacity:true)
        count=0;batches.removeAll(keepingCapacity:true)
    }
    func submit(index:Int,party:StreetParty,back:Bool,pixels:Float) {
        if pixels<0.92 {return}
        let level=pixels>133 ? 0:pixels>39 ? 1:pixels>10 ? 2:3
        for j in 0..<(party.isGroup ? 3:1) {
            guard let actor=party.actor(j,back:back) else{continue}
            groups[actor.model.rawValue*4+level].append(Instance(index:index,actor:actor))
            count+=1
        }
        if let asset=party.attachment {
            groups[asset.rawValue*4+level].append(Instance(index:index))
            count+=1
        }
    }
    func parked(_ point:V3,_ axis:V2,_ grade:Float,id:Int,mode:SmallVehicle,pixels:Float) {
        guard pixels>1.13,stationary.count<32768 else{return}
        let shape:StreetMesh=mode == .shared ? .shared:mode == .electric ? .electric:.motorcycle
        let level=pixels>143 ? 0:pixels>42 ? 1:pixels>12 ? 2:3
        groups[shape.rawValue*4+level].append(Instance(index:0,fixed:stationary.count))
        stationary.append(Stationary(p:point,d:axis,slope:grade,id:id,mode:mode))
        count+=1
    }
    func stage(_ slot:FrameSlot,_ actors:[Move],blend:Float,time:Float)throws{
        if count==0{return}
        let stride=WalkPose.rows*MemoryLayout<V4>.stride
        if slot.joints.length<count*stride {
            guard let fresh=vertices.device.makeBuffer(length:(count+24)*stride,options:.storageModeShared) else{throw Violation("capacity")}
            slot.joints=fresh
        }
        let buffer=slot.joints.contents().assumingMemoryBound(to:V4.self)
        var offset=0
        for k in groups.indices where !groups[k].isEmpty {
            batches.append(CarBatch(number:k,first:offset*16,count:groups[k].count))
            for request in groups[k] {
                let dest=UnsafeMutableBufferPointer(start:buffer.advanced(by:offset),count:WalkPose.rows)
                offset+=WalkPose.rows
                if request.mark>=0 {
                    paint[request.mark].write(dest)
                    continue
                }
                if request.fixed>=0 {
                    let q=stationary[request.fixed]
                    RollingPose(parked:q.p,direction:q.d,grade:q.slope,mode:q.mode).bicycle(dest,id:q.id,courier:false,parked:true)
                    continue
                }
                if request.index<0 {
                    let passenger=visitors[~request.index]
                    let pose=WalkPose(standing:passenger.feet,facing:passenger.direction,actor:passenger.actor,clock:time)
                    pose.standing(into:dest)
                    if k%4<=1 {slot.pavement.steps(pose,dest)}
                    continue
                }
                let v=actors[request.index]
                if let actor=request.actor {
                    if actor.mode.riding {
                        RollingPose(v,actor.mode,blend:blend).rider(dest,actor:actor,time:time)
                    } else {
                        let pose=WalkPose(v,blend:blend,id:actor.person.id,clock:time,actor:actor)
                        pose.write(v,blend:blend,into:dest)
                        if k%4<=1 {slot.pavement.steps(pose,dest)}
                    }
                } else if let p=v.party {
                    if p.mode.riding {
                        RollingPose(v,p.mode,blend:blend).bicycle(dest,id:p.lead.id,courier:p.courier)
                    } else {
                        let pose=WalkPose(v,blend:blend,id:p.lead.id,clock:time,actor:p.actor(0,back:false))
                        pose.accessory(v,party:p,blend:blend,into:dest)
                    }
                }
            }
        }
    }
    func encode(_ encoder:DrawPass,_ state:MTLRenderPipelineState,_ slot:FrameSlot) {
        if batches.isEmpty{return}
        encoder.gpu.setRenderPipelineState(state)
        encoder.buffer(vertices,1)
        for batch in batches {
            let range=meshes[batch.number]
            encoder.buffer(slot.joints,2,offset:batch.first)
            encoder.indexed(range,type:.uint32,indices:indices,instances:batch.count)
        }
    }
}
