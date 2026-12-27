import simd
import Foundation

/// Measured between axle groups, in the same coordinates as the body mesh.
/// For articulated vehicles the tractor steers and the trailing unit cuts in.
struct SteeringGeometry:Sendable {
    let length,width,wheelbase,trailerBase:Float
    init?(_ user:RoadUser,stock:VehicleModel?) {
        let model:VehicleModel
        if let stock {model=stock}
        else if user == .publicBus {model = .city12}
        else if user == .freightTruck {model = .boxTruck}
        else {return nil}
        let fire=model == .fireTender || model == .rescueRig || model == .ladderTruck
        guard model.group == .busFleet || model.group == .largeTrucks || fire else{return nil}
        length=model.long;width=model.width
        if let coupling=RoadCoupling(model) {
            wheelbase=coupling.steering-coupling.drive
            trailerBase=coupling.length
        }else{
            let axles=model.group == .busFleet ? model.coachAxles:model.commercialAxles
            let bus=model.group == .busFleet
            let rear=bus ? axles.dropLast():axles.dropFirst()
            wheelbase=abs((bus ? axles.last!:axles.first!)-rear.reduce(0,+)/Float(rear.count))
            trailerBase=0
        }
    }
    var forwardRun:Float {min(5.6,0.36*wheelbase+0.08*length+0.23*trailerBase)}
    var minimumRadius:Float {max(4.35,0.98*wheelbase+0.11*length+0.34*trailerBase)}
    var cornerSpeed:Float {clamp(sqrt(1.7*minimumRadius),2.9,5.1)}

    /// Preserve both lane endpoints and tangents. Leave the front of the
    /// approach straight so the rear axle reaches the kerb before steering.
    func corner(_ link:Connector,node:Junction)->[V3]? {
        guard let start=link.points.first,let finish=link.points.last,
              let src=node.arms.first(where:{$0.id==link.from.arm}),
              let dst=node.arms.first(where:{$0.id==link.to.arm}) else{return nil}
        let f = -(src.mouth?.tangent ?? src.outward),out=dst.mouth?.tangent ?? dst.outward
        let chord=finish.plane-start.plane
        let cross=cross2(f,out)
        guard abs(cross)>0.38 else{return nil}
        let run=cross2(chord,out)/cross,leg=cross2(f,chord)/cross
        guard run>3,leg>3 else{return nil}
        let delay=min(forwardRun,run*0.39,max(0,run-minimumRadius*0.59))
        guard delay>0.12 else{return nil}
        let lead=start.plane+f*delay
        let control=lead+f*((run-delay)*0.58)
        let tangent=finish.plane-out*min(leg*0.55,(run-delay)*0.82)
        var path=[start]
        let n=max(2,Int(ceil(delay/0.72)))
        for k in 1...n {path.append(xyz(lerp(start.plane,lead,Float(k)/Float(n)),start.y))}
        for k in 1...24 {
            let t=Float(k)/24
            path.append(xyz(Alignment.cubic(lead,control,tangent,finish.plane,t),mixF(start.y,finish.y,smooth(t))))
        }
        return path
    }
}

extension VehicleModel {
    var coachAxles:[Float] {articulatedBus ? [-5.01,2.21,5.02]:self == .shuttle8 ? [-2.451,1.514]:[-3.33,3.21]}
    var commercialAxles:[Float] {
        let engine=self == .fireTender || self == .rescueRig || self == .ladderTruck
        let large=group == .largeTrucks || engine
        let front=long*0.5-(large ? 1.361:0.951),rear = -long*0.5+(large ? 1.677:0.911)
        if self == .tractorTrailer {
            let split=long*0.5-2.552
            return [front,split-1.66,split-2.87,rear+2.27,rear+1.12,rear]
        }
        return large && (!engine || self == .ladderTruck) ? [front,rear+1.294,rear]:[front,rear]
    }
}
