import Foundation
import simd

/// A backward brake curve is computed only for dispatched lines, flights and
/// heavy road combinations. Ordinary cars retain the lane-based controller.
struct OperatingCurve:Sendable,Codable,Equatable {
    let squared:[Float],acceleration:Float,brake:Float
    func maximum(_ i:Int,_ fraction:Float)->Float {
        guard i>0,i<squared.count else{return .infinity}
        return sqrt(max(0.09,mixF(squared[i-1],squared[i],fraction)))
    }
    func valid(points:Int)->Bool {
        squared.count==points && (0.1...10).contains(acceleration) && (0.1...10).contains(brake)
        && squared.allSatisfy{(0...250000).contains($0)}
    }
    init(_ trip:Journey,stock model:VehicleModel,speed:Float,stockBody:TransitBody?=nil) {
        let flying=model.aerial,rail=model.isRail
        let drone=model.isDrone
        let brake:Float=rail ? 0.97:flying ? 3.1:2.46
        let accel:Float=stockBody?.acceleration ?? (rail ? 0.79:flying ? 3.86:1.32)
        let path=trip.points
        let maximum=min(speed,model.topSpeed/3.6)
        let lateral:Float=rail ? 1.06:flying ? 5.8:1.94
        var limits=Array(repeating:maximum*maximum,count:path.count)
        var segment=Array(repeating:Float(0),count:path.count)
        let last=path.count-1
        for i in 1...last {
            let a=path[i]-path[i-1]
            let s=length(a);segment[i]=s
            if flying {
                let vertical:Float=a.y>0 ? (drone ? 4.46:7.6):(drone ? 3.85:5.8)
                let bound=vertical*s/max(0.001,abs(a.y))
                limits[i]=min(limits[i],bound*bound)
                limits[i-1]=min(limits[i-1],bound*bound)
            }
            if i<last {
                let b=path[i+1]-path[i]
                let aa=a.plane,bb=b.plane
                let den=2*abs(cross2(aa,bb))
                if den>0.00001 && min(length_squared(aa),length_squared(bb))>0.201 {
                    let radius=length(aa)*length(bb)*length(aa+bb)/den
                    limits[i]=min(limits[i],max(1,lateral*radius))
                }
            }
            if trip.stops.contains(i) {limits[i]=0}
        }
        if rail || flying {limits[last]=0}
        for i in stride(from:last,through:1,by:-1) {
            limits[i-1]=min(limits[i-1],limits[i]+2*brake*segment[i])
        }
        squared=limits;acceleration=accel;self.brake=brake
    }
}
extension TransitKind {
    var permission:RoadUser {
        switch self{
        case .train,.subway,.monorail:.train
        case .brt:.brtBus
        case .freightRail:.cargoRail
        case .taxi:.taxiCab
        case .walking:.pedestrian
        case .bike:.cyclist
        default:.publicBus
        }
    }
    var duty:FleetDuty? {
        switch self {
        case .train:.railDuty
        case .taxi:.taxiDuty
        case .bus,.coach,.brt:.coachDuty
        default:nil
        }
    }
}
extension Town {
    func depot(_ line:Line)->Lot? {
        guard line.route==nil,let id=line.fleet?.depot else{return nil}
        return lots.first{$0.id==id}
    }
    /// The same resolver drives timetables, physical dispatch and the stock
    /// picker. A depot change never rewrites a player's pinned vehicle.
    func allocation(_ line:Line,seed:Int,graph:StreetGraph?=nil)->StockAllocation {
        guard let duty=line.mode.duty,line.route==nil else{
            return StockAllocation(line.body.rollingStock,body:line.body)
        }
        let base=depot(line)
        if line.fleet?.depot != nil {
            guard let base,base.duties.contains(duty) else{return StockAllocation(issue:.serviceMissingBase)}
            if !base.inService || base.reliability<0.3 {return StockAllocation(issue:.serviceDormant)}
        }
        let models=models(duty,at:base)
        let roads=graph?.policies(self)
        func legal(_ power:PowerSource)->Bool {
            guard let group=duty.regulatedClass else{return true}
            if cityPolicy.law.denies(group,power:power){return false}
            if let graph,let roads,roads.affected {return roads.accepts(line,power:power,in:graph)}
            return true
        }
        if duty == .taxiDuty {
            let allowed=models.filter{legal($0.power)}
            guard let stock=pool.select(duty,seed:line.id,eligible:allowed) else{
                return StockAllocation(issue:models.isEmpty ? .serviceNoOverlap:.serviceLaw)
            }
            return StockAllocation(stock,body:.taxi,count:allowed.count)
        }
        let pinned=line.configuration.vehicle
        let options=pinned.map{[$0]} ?? line.mode.choices
        var available=false
        for body in options {
            guard let v=body.rollingStock else{continue}
            let legacy=line.mode == .train && body == .metroExpress &&
                base?.fleet?.enabled[duty]==nil && pool.enabled[duty]==nil
            if !models.contains(v) && !legacy {continue}
            available=true
            let power:PowerSource=body == .batteryBus || body == .trolleybus ? .batteryDrive:v.power
            if legal(power) {return StockAllocation(v,body:body)}
        }
        return StockAllocation(issue:available ? .serviceLaw:.serviceNoOverlap)
    }

    func assignedStock(_ line:inout Line,seed:Int,graph:StreetGraph?=nil)->VehicleModel? {
        let selection=allocation(line,seed:seed,graph:graph)
        line.taxiStock=line.mode == .taxi ? selection.model:nil
        line.allocatedBody=line.fleet?.vehicle==nil && line.mode.duty != nil ? selection.body:nil
        return selection.model
    }
}
enum StockFailure:String,Sendable {case serviceMissingBase,serviceDormant,serviceNoOverlap,serviceLaw}
struct StockAllocation:Sendable {
    let model:VehicleModel?
    let body:TransitBody?
    let issue:StockFailure?
    let count:Int
    init(_ model:VehicleModel?=nil,body:TransitBody?=nil,count:Int=1,issue:StockFailure?=nil) {
        self.model=model;self.body=body;self.issue=issue;self.count=issue==nil ? count:0
    }
}
