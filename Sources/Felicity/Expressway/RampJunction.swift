import Foundation
import simd
import FelicityContracts

struct RampTie:Sendable {
    let link:StackRamp
    let branch,host:Int
    var lower:Bool {host==link.lower}
    var sign:Int {lower ? link.sign:link.upperSign}
    var outbound:Bool {host==link.start}
    var away:Int {outbound ? sign:-sign}
    var station:Float {lower ? link.lowAt:link.highAt}
    /// The opposite carriageway can share an exact station, but two
    /// separate longitudinal nodes need at least ten metres between them.
    func snap(_ m:Float,roads:[Road])->Float {
        guard link.bend != nil else{return m}
        var best=m,near:Float=3.1
        for r in roads where r.id != branch {
            guard let q=r.connector,q.touches(host) else{continue}
            let other=RampTie(link:q,branch:r.id,host:host)
            let d=m-other.station
            let space=sign==other.sign ? Self.separation(link,q):10
            let target=sign != other.sign && abs(d)<3 ? other.station:
                       other.station+(d>=0 ? 1:-1)*(space+0.12)
            let cost=abs(m-target)
            if cost<near && (abs(d)<space || target==other.station) {near=cost;best=target}
        }
        return best
    }
    static func separation(_ a:StackRamp,_ b:StackRamp)->Float {
        max(42,min(104,max(a.taper,b.taper)+6))
    }
    func open(_ m:Float,_ side:Float)->Bool {
        let x=(m-station)*Float(away)
        return side*Float(sign)>0 && x > -2 && x<link.taper*0.93
    }
}
extension Junction {
    /// Through arcs preserve lane rank. Only the outer traffic lane of the
    /// selected carriageway can feed a slip or receive its merging traffic.
    func rampConnections(_ ties:[RampTie])->[Connector] {
        guard let host=ties.first?.host,let a=arms.first(where:{$0.road==host && $0.along>0}) else{return []}
        let s=a.style
        var list=[Connector]()
        for sign in [-1,1] {
            let t=a.outward*Float(sign)
            for i in 0..<s.count where s.sign(i)==sign || s.reversible(i) {
                let p=center+xyz(perp(a.outward)*s.offset(i),0)
                let first=LaneEnd(road:host,lane:i,along:-sign),last=LaneEnd(road:host,lane:i,along:sign)
                list.append(Connector(from:first,to:last,points:[p-xyz(t*3.1,0),p,p+xyz(t*3.1,0)]))
                if i != s.driveSide(sign).last {continue}
                for tie in ties where tie.sign==sign {
                    let branch=LaneEnd(road:tie.branch,lane:0,along:tie.outbound ? 1:-1)
                    let lateral=perp(t)
                    let v=xyz(t*4,0)
                    let incoming=p-v+xyz(lateral*(tie.outbound ? 0:0.15),0)
                    let outgoing=p+v+xyz(lateral*(tie.outbound ? 0.15:0),0)
                    list.append(Connector(from:tie.outbound ? first:branch,to:tie.outbound ? branch:last,points:[incoming,p,outgoing]))
                }
            }
        }
        return list
    }
}
extension Network {
    mutating func attach(_ ramp:Road,_ map:[Int:Road],to lookup:inout [Int:Int])throws {
        guard let r=ramp.connector else{return}
        for host in [r.lower,r.upper] {
            guard let trunk=map[host] else{throw Violation("rampEnds")}
            let tie=RampTie(link:r,branch:ramp.id,host:host)
            let axis=Chainage(trunk.path),m=tie.station,origin=axis.point(m),p=axis.position(m)
            let key=Self.junctionKey(origin),index=lookup[key] ?? junctions.count
            // A diamond is a normal signalised junction at the foot of
            // the ramp. The upper terminal remains an outer-lane merge.
            if r.diamond && host==r.lower {
                if index==junctions.count {
                    guard index<65536 else{throw Violation("capacity")}
                    lookup[key]=index;junctions.append(Junction(center:origin))
                }
                guard junctions[index].rampTies==nil else{throw Violation("rampConflict")}
                junctions[index].terminalAnchor=r.bend?.ground
                junctions[index].add(trunk,Int(p),p-Float(Int(p)))
                junctions[index].add(ramp,tie.outbound ? 0:ramp.path.count-2,tie.outbound ? 0:1)
                continue
            }
            if index==junctions.count {
                guard index<65536 else{throw Violation("capacity")}
                var node=Junction(center:origin)
                node.add(trunk,Int(p),p-Float(Int(p)))
                node.rampTies=[]
                lookup[key]=index;junctions.append(node)
            }
            guard let existing=junctions[index].rampTies,existing.count<2,
                  !existing.contains(where:{$0.host != host || $0.sign==tie.sign}) else{throw Violation("rampConflict")}
            let end=tie.outbound ? 0:ramp.path.count-1,sign=tie.outbound ? 1:-1
            let heading=unit((ramp.path[end+sign]-ramp.path[end]).plane)
            junctions[index].arms.append(Arm(road:ramp.id,along:sign,outward:heading,pos:Float(end),style:ramp.section))
            junctions[index].rampTies?.append(tie)
        }
    }
}
