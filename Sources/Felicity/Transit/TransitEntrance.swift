import Foundation
import simd

enum SingleDirection:String,Codable,Sendable {
    case outboundOnly,inboundOnly
}
extension Line {
    func runs(back:Bool)->Bool {
        direction != (back ? .outboundOnly:.inboundOnly)
    }
}

/// The actual end of the stair, bridge or marked at-grade access. Store
/// surveyed points in the binding. A street graph can change corridor IDs
/// after any edit, so the pedestrian portals are resolved against it afresh.
struct TransitEntrance:Codable,Sendable,Equatable {
    var xy:V2
    var deck:Float?
    var sign:Int
    var seconds:Float
    var inbound:Bool
    var valid:Bool {
        abs(xy.x)<18000 && abs(xy.y)<18000 && (deck.map{abs($0)<8000} ?? true) &&
        (sign==1 || sign == -1) && (0...7200).contains(seconds)
    }
    struct Portal {
        let node,run,side:Int
        let xy:V2
        let seconds:Float
    }
    func resolve(_ street:StreetGraph,host:Int?)->Portal? {
        // Short search for the adjoining footway. Staircases can be across
        // a plaza from the road. They never connect to the deck or a tunnel.
        let cell=LaneTopology.key(xy)
        let radius=deck==nil ? (host==nil ? 180:50):125
        let reach=(radius+47)/48
        var best=Float(radius),result:Portal?
        for j in -reach...reach {
            for i in -reach...reach {
                guard let bucket=street.lanes.coordinateIndex[cell+i+4096*j] else{continue}
                for id in bucket where !street.structures.contains(id) {
                    let n=street.nodes[id]
                    if let host,n.road != host {continue}
                    let delta=xy-n.xyz.plane
                    let side=host==nil ? (dot(delta,n.normal)<0 ? -1:1):sign
                    guard let section=street.styles[n.road],section.kind != .rail,section.sidewalk(side)>0.15 else{continue}
                    let walk=n.xyz.plane+n.normal*(Float(side)*(section.half-section.sidewalk(side)*0.46))
                    let dist=distance(walk,xy)
                    if dist>best || (dist==best && id>=(result?.node ?? Int.max)) {continue}
                    guard let run=street.routing.address(id),street.lanes.runs[run].pedestrian(side) else{continue}
                    let vertical=deck.map{abs($0-n.xyz.y)/0.65} ?? 0
                    let extra=dist/1.34+vertical
                    result=Portal(node:id,run:run,side:side,xy:xy,seconds:seconds+extra)
                    best=dist
                }
            }
        }
        return result
    }
}
extension BusPlatforms.Survey {
    func entrances(at call:BusCall,network:Network)->[TransitEntrance] {
        let m=position(call)
        var result=[TransitEntrance]()
        for dir in [call.forward,-call.forward] {
            guard var post=post(m,dir:dir,mode:.brt,code:.init(line:0,ordinal:0,paint:0)),
                  post.connectLanding(network),let station=post.rapid else{continue}
            let sign=dir*(station.left ? -1:1)
            let d=perp(post.front)*(station.left ? 1:-1)
            let inner=post.origin.plane-perp(d)*station.exitAt
            let span=station.raised ? (station.landing ?? station.reach):
                max(0,station.reach-road.section.sidewalk(sign)*0.46)
            let path=inner-d*span
            let overhead:Float=station.overpass ? 2*6.21/0.65:0
            let time=4+(span+station.exitAt)/1.34+overhead+(station.raised ? 5:0)
            result.append(.init(xy:path,deck:station.raised ? post.origin.y:nil,sign:sign,
                                seconds:time,inbound:dir != call.forward))
        }
        return result
    }
}
extension BusCall {
    func platforms(for line:Line,street:StreetGraph)->[TransitEntrance.Portal] {
        guard problem==nil,let section=street.styles[road] else{return []}
        if let entrances {
            return entrances.compactMap{door in
                guard line.runs(back:door.inbound) else{return nil}
                let host=door.deck==nil && section.sidewalk(door.sign)>0.15 ? road:nil
                return door.resolve(street,host:host)
            }
        }
        var list=[TransitEntrance.Portal]()
        for reverse in [false,true] where line.runs(back:reverse) {
            guard let stop=berth(street,reversing:reverse,mode:line.mode) else{continue}
            let lane=street.lanes.lanes[stop.at.lane],run=lane.corridor
            guard section.sidewalk(lane.sign)>0.15,street.lanes.runs[run].pedestrian(lane.sign) else{continue}
            let point=street.footPoint(run,stop.at.station,lane.sign)
            let depth=max(0,abs(section.half)-abs(lane.offset)-section.widthOfLane(lane.number)/2)
            list.append(.init(node:stop.node,run:run,side:lane.sign,xy:point.plane,seconds:depth/1.34))
        }
        return list
    }
}

