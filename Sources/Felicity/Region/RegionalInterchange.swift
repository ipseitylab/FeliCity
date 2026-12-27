import Foundation
import simd
import FelicityContracts

/// Reserve the middle section for the interchange. The two approaches and
/// the city street remain independent drawings in the road editor.
struct RegionalInterchange {
    let center,crossAxis:V2
    let landing:V2
    let height:Float?
    var main:V2 {perp(crossAxis)}
    static let reach:Float=640

    // Prefer dry, gently sloping ramp sites. Leave the starting block on
    // the local street beyond the last merge. A generated district already has
    // a street tangent and a deck elevation to continue.
    static func candidates(start:V2,land:Land,connection:(end:V2,height:Float?,heading:V2)?)->[Self] {
        var sites=[(Float,Self)]()
        func consider(_ site:Self,_ penalty:Float) {
            let c=site.center
            guard simd_reduce_max(abs(c))<RegionalApproach.edge-900 else{return}
            let level=land.h(c)
            guard level>1,land.depth(c)<0.1 else{return}
            var cost=penalty
            for a:Float in [-290,-145,0,145,290] {
                for b:Float in [-290,-145,0,145,290] {
                    let q=c+site.main*a+site.crossAxis*b
                    cost+=abs(land.h(q)-level)+min(20,land.depth(q))*4
                }
            }
            sites.append((cost,site))
        }
        if let connection,let y=connection.height {
            for d:Float in [825,1050,1300,1680,2080,2500] {
                consider(Self(center:connection.end+connection.heading*d,crossAxis: -connection.heading,
                              landing:connection.end,height:y),(d-825)*0.055)
            }
        }else{
            for i in 0..<16 {
                let theta=Float(i)*Float.pi/8
                let u=V2(sin(theta),cos(theta))
                for d:Float in [510,650,820,1450,1850] {
                    let c=start-u*d
                    let end=start+u*320
                    guard simd_reduce_max(abs(end))<RegionalApproach.edge-24 else{continue}
                    consider(Self(center:c,crossAxis:u,landing:end,height:nil),(d-510)*0.14+Float(i)*0.9)
                }
            }
        }
        return sites.sorted{$0.0<$1.0}.map(\.1)
    }

    func build(in plan:inout Plan,land:Land)throws->Bool {
        let reach=Self.reach
        var freeway=Section.preset(.freeway)
        freeway.crossDesign = .crossStraight
        let start=center-crossAxis*reach
        // Both axes are controlled-access highways. Existing settlements
        // supply their own street. In a new town the municipal frontage
        // starts beyond the last taper, on a separate local drawing.
        let exit=height == nil ? center+crossAxis*max(reach,distance(center,landing)-540):landing
        let ground=RegionalApproach.survey([start,center,exit],step:8)
        let lowerID=plan.nextID
        plan.add(Alignment.grade(ground,freeway,land,to:height),freeway,group:399_999)
        plan.roads[plan.roads.count-1].surveyWorks(land)
        let lower=plan.roads.last!
        if height==nil {
            let street=Section.preset(.street)
            let local=RegionalApproach.survey([exit,landing],step:8)
            plan.add(Alignment.grade(local,street,land,from:lower.path.last!.y),street,group:Road.civicStreetGroup)
            plan.roads[plan.roads.count-1].surveyWorks(land)
        }
        // Fit a smooth crest above the lower freeway, retaining normal highway
        // grades at both abutments and the ends of the drawing.
        let axis=RegionalApproach.survey([center-main*reach,center,center+main*reach],step:8)
        var deck=Alignment.grade(axis,freeway,land)
        let y=lower.path[ground.firstIndex(of:center)!].y+10
        for i in deck.indices {
            let run=abs(dot(deck[i].plane-center,main))
            deck[i].y=mixF(y,deck[i].y,smooth((run-64)/310))
        }
        // Clip the two descents independently so a natural slope and the
        // bridge transition cannot add up to an excessive combined grade.
        let middle=axis.count/2
        for sign in [-1,1] {
            var j=middle
            while deck.indices.contains(j+sign) {
                let k=j+sign
                let limit=freeway.designSlope*distance(axis[k],axis[j])
                deck[k].y=clamp(deck[k].y,deck[j].y-limit,deck[j].y+limit)
                j=k
            }
        }
        plan.add(deck,freeway,group:399_999)
        plan.roads[plan.roads.count-1].surveyWorks(land)
        plan.roads[plan.roads.count-1].crossOrders=[TransferOrder(under:lowerID,anchor:center,policy:.crossLeaf)]
        let upper=plan.roads.last!
        guard let crossing=CrossSurvey(lower,upper,near:center) else{return false}
        let base=try Network(plan,land:land)
        var ramps=crossing.design(.crossLeaf,base,land:land,others:plan.roads,starting:plan.nextID)
        guard ramps.count==8 else{return false}
        for i in ramps.indices {ramps[i].group=399_999}
        plan.roads+=ramps
        plan.nextID+=ramps.count
        for side:Float in [-1,1] {
            let point=side<0 ? deck.first!:deck.last!
            let outside=RegionalApproach.limit(point.plane,main*side)
            try plan.addApproach(outside,point.plane,from:nil,to:point.y,land:land)
        }
        return true
    }
}

extension Plan {
    /// Fresh surveys only. An imported highway, an authored landscape or a
    /// save (including a demolished interchange) owns its existing geometry.
    mutating func startRegionalRoad(land:Land,start:V2,preferred:Int?=nil)throws {
        guard !roads.contains(where:{$0.gateEnd != nil}) else{return}
        let streets=Set(roads.filter{$0.section.canServeBorder}.map(\.id))
        let connection=streets.isEmpty ? nil:RegionalApproach.road(to:self,local:streets,start:start,land:land,preferred:preferred)
        for site in RegionalInterchange.candidates(start:start,land:land,connection:connection).prefix(6) {
            try Task.checkCancellation()
            var trial=self
            guard try site.build(in:&trial,land:land) else{continue}
            self=trial
            return
        }
    }
}
