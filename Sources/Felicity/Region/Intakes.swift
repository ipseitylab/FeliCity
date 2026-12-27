import Foundation
import simd

enum WaterRole:String,Sendable {
    case riverIntake,riverOutfall,deepIntake,flowStudy
    var withdrawal:Bool {self == .riverIntake || self == .deepIntake}
}
extension Engineering {
    func waterRole(_ use:Use)->WaterRole? {
        switch use {
        case .waterworks:return intake == .pump || intake == .desalination ? .riverIntake:.flowStudy
        case .treatment:return treatment == .inlandTreatment ? .flowStudy:.riverOutfall
        case .power:
            if generator == .oceanThermal {return .deepIntake}
            if generator == .hydroelectric {return .flowStudy}
            return nil
        case .port:return .flowStudy
        default:return nil
        }
    }
    var automaticWater:Bool {autoTap ?? (tap==nil)}

    /// Existing explicit fittings remain fixed across load and relocation.
    /// Switching an automatic plant to an inland process retires its old pipe.
    mutating func connectWater(_ use:Use,at origin:V2,on land:Land) {
        guard automaticWater else{return}
        receivingLevel=nil
        guard let role=waterRole(use),role != .flowStudy else {
            if autoTap==true {tap=nil}
            return
        }
        autoTap=true
        tap=land.shorePoint(origin,role:role)
        if let tap,role == .riverOutfall {
            let h=land.h(tap)
            receivingLevel=h<0 ? 0:h+land.depth(tap)
        }
    }
}
extension Land {
    /// Stagnant water above dry ground can be the facility's own backwater.
    /// A charted upland channel can also receive effluent, provided the
    /// current remains connected to a natural, clean flow.
    func receivingWater(at p:V2)->Bool {
        if h(p)<(-0.07) {return true}
        let fluid=fluid(p)
        guard fluid.x>0.38,fluid.w<fluid.x*0.034 else{return false}
        let heading=waterHeading(p)
        if heading.source == .riverSurvey {return true}
        guard heading.source == .localDischarge,heading.speed>0.21 else{return false}
        return depth(p-heading.axis*32)>0.28 && depth(p+heading.axis*32)>0.28
    }
    /// A bounded coarse-to-fine shore search. A water sample must belong to
    /// the same addressable cell the utility solver will subsequently debit.
    /// Select deeper, clean water for drinking and avoid costly long runs.
    func shorePoint(_ origin:V2,role:WaterRole,reach:Float=1190)->V2? {
        let depthNeeded:Float=role == .deepIntake ? 6.02:role == .riverIntake ? 0.24:0.09
        var best:V2?,cost=Float.infinity
        func consider(_ p:V2) {
            guard territory.allows(p) else{return}
            let d=distance(origin,p)
            guard d<=reach+6,d<=cost+6 else{return}
            let source=ServiceDispatch.source(p,land:self)
            let d2=distance(origin,source.point)
            guard d2<=reach,territory.allows(source.point) else{return}
            let h=depth(source.point)
            guard h>=depthNeeded else{return}
            if role == .riverOutfall && !receivingWater(at:source.point) {return}
            let pollution=role.withdrawal ? min(1,source.contamination)*215:0
            let draw:Float=role.withdrawal ? max(0,3.0-h)*12:max(0,0.56-h)*16
            let score=d2+draw+pollution
            if score<cost {cost=score;best=source.point}
        }
        consider(origin)
        var radius:Float=4
        while radius<min(cost+9,reach+6) {
            let stride:Float=radius<=56 ? 4:radius<=156 ? 8:radius<=360 ? 16:30
            let steps=max(1,Int(ceil(radius/stride)))
            for i in -steps..<steps {
                let offset=radius*Float(i)/Float(steps)
                consider(origin+V2(offset,-radius));consider(origin+V2(radius,offset))
                consider(origin+V2(-offset,radius));consider(origin+V2(-radius,-offset))
            }
            radius+=stride
        }
        if let anchor=best {
            let step:Float=RegionalGrid.inCore(anchor) ? 4:8
            let n=reach<160 ? 2:Int(ceil(24/step))
            for i in -n...n {for j in -n...n {
                consider(anchor+V2(Float(i),Float(j))*step)
            }}
        }
        return best
    }
}
extension Lot {
    mutating func attachWater(_ land:Land) {
        guard kind == .waterworks || kind == .treatment || kind == .power else{return}
        var service=engineer
        service.connectWater(kind,at:center,on:land)
        if service != engineer {plant=service}
    }
}
extension Town {
    /// Retry once per day if a river changes course. A player-selected
    /// fitting is never silently moved, even if its current column is dry.
    mutating func maintainIntakes(_ land:Land) {
        for i in lots.indices where lots[i].kind == .waterworks || lots[i].kind == .treatment || lots[i].kind == .power {
            let fitting=lots[i].engineer
            guard fitting.automaticWater,let role=fitting.waterRole(lots[i].kind),role != .flowStudy else{continue}
            if let tap=fitting.tap,distance(tap,lots[i].center)<1200,land.depth(tap)>(role == .deepIntake ? 6:0.09),
               role != .riverOutfall || land.receivingWater(at:tap){continue}
            if fitting.autoTap==nil || hour%24==lots[i].id%24 {lots[i].attachWater(land)}
        }
    }
}
