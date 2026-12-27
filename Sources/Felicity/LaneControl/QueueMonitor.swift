import Foundation
import simd

enum QueueCause:String,Codable,Sendable {
    case signalQueue,vehicleQueue,boxQueue,priorityQueue,incidentQueue,parkingQueue,spanQueue,secondLineQueue
    var icon:String {
        switch self {
        case .signalQueue:"light.beacon.max.fill"
        case .vehicleQueue:"car.2.fill"
        case .boxQueue:"square.dashed"
        case .priorityQueue:"arrow.triangle.merge"
        case .incidentQueue:"exclamationmark.triangle.fill"
        case .parkingQueue:"parkingsign.circle.fill"
        case .spanQueue:"point.topleft.down.to.point.bottomright.curvepath.fill"
        case .secondLineQueue:"arrow.turn.up.left"
        }
    }
}

/// Diagnose a queue at its head, not at each following car. One pass per
/// simulated second, with the same occupancy and reservations as the solver.
struct TrafficQueues:Codable,Sendable {
    struct Line:Codable,Identifiable,Sendable {
        var id:Int
        var first:Int
        var head:V3
        var lane:LaneEnd?
        var junction:Int?
        var wait:Float
        var count:Int
        var length:Float
        var cause:QueueCause
    }
    var stops=0,over30=0,over90=0
    var longest:Float=0
    var lines=[Line]()
    init(){}
    init(_ cars:[Move],field:StreetOccupancy,decisions:IntersectionArbiter,graph:LaneTopology,town:Town,
         frontage:FrontageHazards?=nil) {
        struct Joint {var head:Int,leader:Int?,count:Int,front:Float,wait:Float,metres:Float}
        var queue=[Int:Joint]()
        for i in cars.indices {
            let m=cars[i]
            guard m.wait>0.99,m.travelsOnRoad,m.kind != 4,m.kind != 9,
                  let driver=m.driver,driver.dwell<=0 else{continue}
            stops+=1;longest=max(longest,m.wait)
            if m.wait>=30 {over30+=1}
            if m.wait>=90 {over90+=1}
            let lead=field.drivingLeader(i,for:m)
            queue[driver.id]=Joint(head:i,leader:lead.gap<9 ? lead.id:nil,count:1,
                                  front:lead.gap,wait:m.wait,metres:m.dimensions.x)
        }
        guard !queue.isEmpty else{return}
        var root=[Int:Int](),chains=[Int:Joint]()
        for (id,item) in queue {
            var n=id
            var path=[Int]()
            while let next=queue[n]?.leader,queue[next] != nil,root[n]==nil {
                if let k=path.firstIndex(of:n) {n=path[k...].min() ?? n;break}
                path.append(n);n=next
            }
            let key=root[n] ?? n
            root[id]=key
            for entry in path {root[entry]=key}
            guard var first=chains[key] ?? queue[key] else{continue}
            if id != key {
                first.count+=1;first.metres+=item.metres+max(0,min(9,item.front))
                first.wait=max(first.wait,item.wait)
            }
            chains[key]=first
        }
        for (id,line) in chains where line.count>1 || line.wait>3 {
            let i=line.head,m=cars[i]
            let gate=m.approach()
            let near=gate.map{($0.line-m.distance)<125} ?? false
            let source:LaneEnd?
            if let gate,near {source=gate.source}
            else if let l=m.currentLane,graph.lanes.indices.contains(l) {
                let key=graph.lanes[l];source=LaneEnd(road:key.road,lane:key.number,along:-key.sign)
            }else{source=nil}
            let cause:QueueCause
            if town.lift[m.road]==true {cause = .spanQueue}
            else if town.incidents[m.road] != nil || frontage?.slow.contains(m.currentLane ?? -1)==true ||
                town.accidents?.contains(where:{$0.road==m.road && $0.obstructs(m) != nil})==true {cause = .incidentQueue}
            else if m.driver?.stageStop != nil {cause = .secondLineQueue}
            else if m.onSite != nil {cause = .parkingQueue}
            else if decisions.verdicts[i]?.red==true {cause = .signalQueue}
            else if let gate,near,!field.freeExit(of:gate,for:i,network:graph) {cause = .boxQueue}
            else if decisions.verdicts[i]?.granted==false {cause = .priorityQueue}
            else {cause = .vehicleQueue}
            lines.append(Line(id:id,first:m.road,head:field.members[i].position,lane:source,
                              junction:near ? gate?.junction:nil,wait:line.wait,count:line.count,
                              length:line.metres,cause:cause))
        }
        lines.sort{a,b in
            let lhs=a.wait+Float(a.count)*2,rhs=b.wait+Float(b.count)*2
            return lhs==rhs ? a.id<b.id:lhs>rhs
        }
        if lines.count>12 {lines.removeLast(lines.count-12)}
    }
}
extension Studio {
    func inspectQueue(_ q:TrafficQueues.Line){
        guard !busy else{return}
        jumpTo(q.head.plane,range:clamp(84+q.length,88,230))
        if let key=q.junction,built.net.junctions.indices.contains(key) {
            selectJunction(key,point:q.head.plane)
            if let source=q.lane,let node=signalNode,node.inputs.contains(source) {
                director.source=source;roadID=source.road
            }
            director.page=signalNode?.program(city.town.rules) != nil ? .phasing:.turns
        }else{
            director.center=nil;director.cursor=q.head.plane;director.source=q.lane;roadID=q.lane?.road ?? q.first
            director.page = .segmentPolicy
        }
        panel=true
    }
}
