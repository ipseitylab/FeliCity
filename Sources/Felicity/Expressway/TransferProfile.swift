import Foundation
import simd
import FelicityContracts

extension TransferCurve {
    func build(_ link:StackRamp,_ lower:Road,_ upper:Road,land:Land,id:Int,
               axes:StackSurvey.Pair?=nil,network:Network?=nil)throws->Road {
        let groundAxis=axes?.ground ?? Chainage(lower.path),deckAxis=axes?.deck ?? Chainage(upper.path)
        if form == .diamondRamp {
            return try diamond(link,lower,upper,land:land,id:id,groundAxis:groundAxis,deckAxis:deckAxis,network:network)
        }
        let parallelRise=followsCurve ? nil:summit
        guard valid,groundAxis.length>=ground,deckAxis.length>=deck,
              let low=RampSocket(lower,axis:groundAxis,sign:link.sign,station:link.lowAt,
                                 out:link.climbing,taper:link.taper,upper:false,rise:parallelRise,fitted:followsCurve),
              let high=RampSocket(upper,axis:deckAxis,sign:link.upperSign,station:link.highAt,
                                  out:!link.climbing,taper:link.taper,upper:true,rise:parallelRise,fitted:followsCurve),
              low.inside,high.inside else{throw Violation("rampEnds")}
        let departure=link.climbing ? low:high,arrival=link.climbing ? high:low
        let a=departure.body.plane,b=arrival.body.plane
        let u=departure.bearing,v = -arrival.bearing
        let points:[V2]
        switch form {
        case .diamondRamp:throw Violation("rampEnds")
        case .loopRamp:points=try loop(a,u,b,v)
        case .turbineRamp:points=try turbine(a,u,b,v)
        case .skyRamp,.rightSlip:points=try Self.turn(a,u,b,v,outer:form == .rightSlip,early:followsCurve && link.taper<50)
        }
        var path=departure.samples()
        path.reserveCapacity(path.count+points.count+Int(arrival.apron))
        for q in points.dropFirst().dropLast(){path.append(xyz(q,0))}
        path.append(contentsOf:arrival.samples().reversed())
        if !link.climbing {path.reverse()}
        let run=Chainage(path)
        let y0=path[0].y,y1=path.last!.y
        let levelSpan=run.length,lowerLead:Float=min(20,0.37*link.taper)
        let clearSpan=levelSpan-2*lowerLead
        guard clearSpan>83,clearSpan<5300 else{throw Violation("rampLength")}
        let rise=try followsCurve ? RampCrest(low,high,level:summit ?? 0,length:levelSpan,stagger:link.climbing && form == .turbineRamp):nil
        // Endpoints retain their hosts' true longitudinal slope through
        // the nose. Roll into a vertical curve before crossing any lanes.
        func altitude(_ s:Float)->Float {
            if let rise {return rise.height(s)}
            if let summit {
                if s<low.apron {return mixF(y0,summit,StackRamp.gradeFraction((s-lowerLead)/(low.apron-lowerLead)))}
                if levelSpan-s<high.apron {
                    return mixF(y1,summit,StackRamp.gradeFraction((levelSpan-s-lowerLead)/(high.apron-lowerLead)))
                }
                return summit
            }
            let difference=y1-y0
            if low.service && difference>6 {
                // Cross protected cycle/bus strips only after clearing the
                // diversion. This second vertical curve removes the grade
                // break before the branch sweeps across the footway.
                let knee=min(y1,y0+6.48)
                if s<low.apron {return mixF(y0,knee,StackRamp.gradeFraction((s-lowerLead)/(low.apron-lowerLead)))}
                return mixF(knee,y1,StackRamp.gradeFraction((s-low.apron)/(levelSpan-low.apron-lowerLead)))
            }
            return mixF(y0,y1,StackRamp.gradeFraction((s-lowerLead)/clearSpan))
        }
        for i in path.indices {
            let s=run.stations[i],t=run.length-s
            var y=altitude(s)
            if rise == nil && (s<low.apron || t<high.apron) {
                let atLow=s<low.apron
                let d=atLow ? s:t,base=atLow ? y0:y1
                let blend=(d/(lowerLead*2.45)).quinticEase
                y+=(path[i].y-base)*(1-blend)
                y+=0.018*blend
            }
            path[i].y=y
        }
        var r=link
        r.edge=low.service ? low.shelf+3.04:0
        r.shelter=low.service ? low.apron+11:link.taper
        return try finish(path,run:run,link:r,lower:lower,upper:upper,high:high,land:land,id:id,network:network)
    }

    /// Input runs from the lower host to the upper host, including when
    /// traffic flows downhill. Test all families against the same envelope.
    func finish(_ points:[V3],run:Chainage,link:StackRamp,lower:Road,upper:Road,high:RampSocket,
                land:Land,id:Int,network:Network?)throws->Road {
        var path=points
        var works=[CivilSpan](),begin:Int?
        let serviceDepth=link.diamond ? lower.section.half+6:link.shelter
        for i in path.indices {
            let s=run.stations[i],t=run.length-s
            let y=path[i].y,q=path[i].plane
            guard land.territory.owns(q,margin:3) else{throw Violation("tileBoundary")}
            if i%3==0 && land.h(q)>y+3.85 {throw Violation("rampGradient")}
            if i>0 {
                let m=(path[i-1]+path[i])*0.5
                let bridge=m.y-land.h(m.plane)>1.32 || land.depth(m.plane)>0.4
                if bridge && begin==nil {begin=i-1}
                if !bridge,let start=begin {
                    works.append(CivilSpan(form:.bridge,start:start,end:i-1));begin=nil
                }
            }
            if let net=network, i%2==0 {
                var conflict=false
                net.around(q){line in
                    if conflict || line.road==id || line.covered {return}
                    if line.road==lower.id && s<serviceDepth+10 {return}
                    if line.road==upper.id && t<high.apron+18 {return}
                    let axis=(line.b-line.a).plane
                    let f=clamp(dot(q-line.a.plane,axis)/max(length_squared(axis),0.00001),0,1)
                    let hit=lerp(line.a,line.b,f)
                    let gap=line.half+2.82+net.extraWidth(line.road,line.i,sign:cross2(axis,q-line.a.plane))
                    if distance_squared(hit.plane,q)<gap*gap {
                        let height:Float=hit.y>y ? 4.98+net.soffit(line.road,line.i):(line.rail ? 7.86:6.37)
                        if abs(hit.y-y)<height {conflict=true}
                    }
                }
                if conflict {throw Violation("rampConflict")}
            }
        }
        if let start=begin {works.append(CivilSpan(form:.bridge,start:start,end:path.count-1))}
        if !link.climbing {
            path.reverse()
            let end=path.count-1
            works=works.reversed().map{CivilSpan(form:.bridge,start:end-$0.end,end:end-$0.start)}
        }
        let survey=Survey(path)
        guard survey.grade<=9.75,survey.radius>=22.5 else{throw Violation("rampGradient")}
        var r=link
        if (followsCurve || link.diamond) && high.service {
            r.upperEdge=high.shelf+3.04
            r.upperShelter=high.apron+11
        }
        var s=Section.preset(.slip)
        let limit=clamp(Int(sqrt(clamp(survey.radius,0,1500)*2.3)*0.72)*5,25,link.diamond ? 40:form == .loopRamp ? 50:75)
        s.configure(0,LaneControl(limit:limit))
        s.lamps=lower.section.lamps || upper.section.lamps
        return Road(id:id,path:path,section:s,group:upper.id,works:works,connector:r)
    }
}

/// Grid of already chosen branches for validating a whole layout without
/// allocating/rebuilding the entire street graph for every candidate.
struct BranchClearance {
    private struct Sample {
        let point:V3
        let terminal:Int?
    }
    private var bins=[Int:[Sample]]()
    private func terminal(_ road:Road,_ p:V3)->Int? {
        guard let link=road.connector,link.diamond else{return nil}
        let q=road.path[link.climbing ? 0:road.path.count-1]
        // Only opposing arms sharing this same stop-line envelope may
        // meet at grade. All other samples keep the full separation.
        return distance_squared(q,p)<(link.singlePoint ? 300:64) ? Network.junctionKey(q):nil
    }
    static func key(_ p:V3)->Int {Int(floor(p.x/12))+Int(floor(p.z/12))*4096}
    mutating func add(_ road:Road){
        for p in road.path {
            let sample=Sample(point:p,terminal:terminal(road,p))
            bins[Self.key(p),default:[]].append(sample)
        }
    }
    func clear(_ road:Road)->Bool {
        if bins.isEmpty{return true}
        for i in stride(from:0,to:road.path.count,by:2) {
            let p=road.path[i],k=Self.key(p)
            for y in -1...1 {for x in -1...1 {
                guard let local=bins[k+x+y*4096] else{continue}
                for s in local where abs(s.point.y-p.y)<6.38 && distance_squared(s.point.plane,p.plane)<38.44 {
                    if let t=s.terminal,t==terminal(road,p) {continue}
                    return false
                }
            }}
        }
        return true
    }
}
