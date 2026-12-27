import Foundation
import simd
import FelicityContracts

/// The upper carriageway and both approaches are a single editable alignment.
/// The lower street keeps its addresses and through lanes. Each end returns
/// to it at a right angle so the two levels only connect at the ramp mouths.
struct TerminalAccess {
    let center,axis,side:V2
    let half:Float
    static let rise:Float=9.6
    var reach:Float {half+194}

    func road(id:Int,grade:(V2)->Float)->Road {
        var section=Section.preset(.street)
        section.profile = .bridge
        section.stacking = .independent
        section.elevation=Self.rise
        func sample(_ x:Float,_ z:Float,_ lift:Float)->V3 {
            let p=center+axis*x+side*z
            return xyz(p,grade(p)+lift)
        }
        func arm(_ sign:Float)->[V3] {
            var path=[V3]()
            // Leave the lower carriageway before descending. Parabolic crests
            // and sags soften the change to the constant approach grade.
            for i in 1...44 {
                let d=Float(i)*4
                let shift=mixF(-0.5,29,smooth(min(1,d/84)))
                let t=clamp(d-44,0,132)
                let run:Float
                if t<20 {run=t*t/40}
                else if t>112 {run=112-(132-t)*(132-t)/40}
                else {run=t-10}
                path.append(sample(sign*(half+d),shift,Self.rise*(1-run/112)))
            }
            for i in 1...10 {
                let a=Float(i)*Float.pi/20
                path.append(sample(sign*(half+176+18*sin(a)),11+18*cos(a),0))
            }
            path.append(sample(sign*reach,0,0))
            return path
        }
        let steps=Int(ceil(half/3))
        var path=Array(arm(-1).reversed())
        for i in -steps...steps {path.append(sample(half*Float(i)/Float(steps),-0.5,Self.rise))}
        path+=arm(1)
        return Road(id:id,path:path,section:section,group:id,works:[CivilSpan(form:.bridge,start:0,end:path.count-1)])
    }
}

extension AirportPlan {
    var viaducts:[TerminalAccess] {
        guard size != .cityField else{return []}
        // One continuous departure level per terminal row. The ramps occupy
        // the empty central strip beyond the last hotel or rail interchange.
        return size.sides.map {sign in
            TerminalAccess(center:location(0,sign*65),axis:axis,side:normal * -sign,
                           half:size == .metroField ? 1450:610)
        }
    }
}

extension Railway {
    var metroHalls:Set<Int> {
        Set(stations.values.filter{$0.design.metro && $0.servesHouse}.map(\.concourse))
    }
}

extension City {
    func railEdit(_ updated:Town,roads:[Road])throws->Edit {
        var change=roads.isEmpty ? Edit(sites:[],after:[],balanceChange:0):try Edit(plan,installing(roads))
        change.cashDelta=updated.balance-town.balance
        change.railChanges=(TransitSnapshot(town),TransitSnapshot(updated))
        return change
    }

    /// Only the transition to a shared concourse commissions a road. Opening
    /// another line at an existing hub must leave player upgrades untouched.
    func withTerminalAccess(_ proposal:TrackPlan,net:Network)throws->TrackPlan {
        guard proposal.accessRoads.isEmpty else{return proposal}
        let railway=town.rapid
        let before=railway.metroHalls
        let added=proposal.stations.filter{$0.servesHouse && $0.design.metro}
        let after=before.union(added.map(\.concourse))
        let halls=(proposal.stations+railway.stations.values).filter{
            $0.design == .highSpeedHall && $0.servesHouse && after.contains($0.concourse)
            && (!before.contains($0.concourse) || railway.stations[$0.id]==nil)
        }
        var result=proposal
        for hall in halls.sorted(by:{$0.id<$1.id}) {
            let network=try result.accessRoads.isEmpty ? net:Network(installing(result.accessRoads),land:land)
            let roads=try terminalApproach(hall.plot,net:network,first:plan.nextID+result.accessRoads.count,rail:proposal)
            result.accessRoads+=roads
            result.cost+=roads.reduce(0){$0+$1.construction}
        }
        return result
    }

    func installing(_ roads:[Road])throws->Plan {
        var next=plan
        for road in roads {
            guard road.id==next.nextID else{throw Violation("staleWork")}
            next.roads.append(road);next.nextID+=1
        }
        try next.validate()
        return next
    }

    /// Prefer an existing straight frontage. On an undeveloped site, provide
    /// an addressable lower street with two open ends for later extensions.
    func terminalApproach(_ plot:Plot,net:Network,first:Int,rail:TrackPlan?=nil)throws->[Road] {
        let airport=rail==nil
        let radius=plot.half.x+8
        let buildings=town.lots.map{Plot($0)}+town.estates.flatMap{$0.flights?.pavements.map(\.plot) ?? []}
        let stations=(Array(town.rapid.stations.values)+(rail?.stations ?? [])).filter(\.servesHouse)
        let nearby=(buildings+stations.map(\.plot)+[plot]).filter{$0.distanceToBoundary(plot.center)<450}
        let tracks=Array(town.rapid.tracks.values)+(rail?.tracks ?? [])
        let signs:[Float]=airport ? [1]:[1,-1]

        func fits(_ road:Road,over host:Int?) -> Bool {
            let width=road.section.half+1
            for p in road.path {
                guard land.territory.owns(p.plane,margin:width),land.depth(p.plane)<0.16 else{return false}
                var clear=true
                net.around(p.plane){s in
                    guard clear,!s.covered,s.road != host else{return}
                    let v=(s.b-s.a).plane
                    let q=lerp(s.a,s.b,clamp(dot(v,p.plane-s.a.plane)/max(length_squared(v),0.0001),0,1))
                    guard distance(p.plane,q.plane)<width+s.half else{return}
                    if abs(p.y-q.y)>=(s.rail ? 8:6.4) {return}
                    if host==nil && !s.rail && abs(p.y-q.y)<1 && abs(dot(unit(v),plot.x))<0.75 {return}
                    clear=false
                }
                if !clear {return false}
            }
            for (a,b) in zip(road.path,road.path.dropFirst()) {
                if abs(a.y-b.y)>road.section.designSlope*distance(a.plane,b.plane) {return false}
                if nearby.contains(where:{$0.touches(a.plane,b.plane,margin:width)}) {return false}
            }
            for track in tracks {
                for p in track.path where distance_squared(p.plane,plot.center)<420*420 && p.y>land.h(p.plane)-4 {
                    if road.path.contains(where:{distance_squared(p.plane,$0.plane)<pow(width+8,2)}) {return false}
                }
            }
            return true
        }

        for fresh in [false,true] {
            for sign in signs {
                let normal=plot.z*sign,curb=plot.center+normal*(plot.half.y+15)
                var center=curb,axis=plot.x,host:Int?
                var additions=[Road]()
                if fresh {
                    let extent=axis*(radius+235)
                    let line=Alignment.line(center-extent,center+extent)
                    let street=Section.preset(.street)
                    let lower=Road(id:first,path:Alignment.grade(line,street,land),section:street,group:first)
                    guard fits(lower,over:nil) else{continue}
                    additions.append(lower)
                }else{
                    guard let h=net.nearest(curb,limit:17),abs(dot(h.tangent,axis))>0.998,
                          let lower=plan.roads.first(where:{$0.id==h.road}),
                          lower.section.kind == .street || lower.section.kind == .avenue,
                          lower.span(at:h.i)==nil else{continue}
                    center=h.point.plane;axis=h.tangent;host=h.road
                }
                for side in [-normal,normal] {
                    let deck=TerminalAccess(center:center,axis:axis,side:side,half:radius)
                    var road=deck.road(id:first+additions.count){land.h($0)+0.32}
                    if let host {
                        var joined=true
                        for i in [0,road.path.count-1] {
                            guard let tie=net.nearest(road.path[i].plane,limit:0.75),tie.road==host,
                                  abs(tie.point.y-road.path[i].y)<0.8 else{joined=false;break}
                            road.path[i]=tie.point
                        }
                        if !joined {continue}
                    }
                    if fits(road,over:host ?? first) {return additions+[road]}
                }
            }
        }
        throw Violation("terminalAccessSpace")
    }
}
