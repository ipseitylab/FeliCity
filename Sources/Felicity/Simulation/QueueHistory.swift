import Foundation
import simd

/// Observation only. The soak driver can retain the history of affected
/// approaches leading up to a stalled checkpoint, including unmodified phases.
struct QueueHistory {
    private let writer:FileHandle
    private let threshold:Float
    init?(_ url:URL?,level:String?) throws {
        guard let url,let level,let wait=Float(level),wait>=10 else{return nil}
        threshold=wait
        let header="hour,seconds,id,vehicle,road,lane,wait,x,z,rate,leader,gap,curb,entry,link,turn,phase,red,granted,stop,out,exitFree,holders,dwell,detours\n"
        try Data(header.utf8).write(to:url)
        writer=try FileHandle(forWritingTo:url)
        try writer.seekToEnd()
    }
    func record(_ c:City,_ graph:StreetGraph)throws {
        let t=c.traffic,vehicles=t.running
        guard vehicles.contains(where:{$0.wait>=threshold}) else{return}
        let field=StreetOccupancy(vehicles,obstructions:t.obstructed)
        let apron=DrivewayYield(vehicles,snapshot:field,lanes:graph.lanes)
        let arbiter=IntersectionArbiter(vehicles:vehicles,snapshot:field,graph:graph.lanes,town:c.town,
                                      time:t.simulationTime,dt:0.1,options:t.preferences,clocks:t.clocks,curbs:apron.limits)
        var rows=""
        for (i,m) in vehicles.enumerated() where m.wait>=threshold {
            guard let d=m.driver else{continue}
            let v=arbiter.verdicts[i],gate=m.approach()
            let ahead=field.drivingLeader(i,for:m)
            var phase = -1,output = -1,holders="",open=true
            if let gate,graph.lanes.junctions.indices.contains(gate.junction) {
                let j=graph.lanes.junctions[gate.junction].node
                phase=j.program(c.town.rules)?.position(at:t.simulationTime,clock:t.clocks?[j.detectorKey]).phase ?? -1
                if graph.lanes.turns.indices.contains(gate.link) {output=graph.lanes.turns[gate.link].dst}
                open=field.freeExit(of:gate,for:i,network:graph.lanes)
                for car in vehicles where car.driver?.granted==true && car.approach()?.junction==gate.junction {
                    holders+="\(car.driver?.id ?? 0):\(car.approach()?.link ?? -1):\(Int(car.wait)) "
                }
            }
            rows+="\(c.town.hour),\(t.simulationTime),\(d.id),\(m.model?.rawValue ?? "base"),\(m.road),\(m.currentLane ?? -1),\(m.wait),\(m.position.x),\(m.position.z),\(m.rate),"
            rows+="\(ahead.id ?? -1),\(ahead.gap),\(apron.limits[d.id] ?? -1),\((gate?.line ?? 0)-m.distance),\(gate?.link ?? -1),\(gate?.turn.rawValue ?? "none"),"
            rows+="\(phase),\(v?.red ?? false),\(v?.granted ?? false),\(v?.stopDistance ?? -1),\(output),\(open),\(holders),\(d.dwell),\(d.detours ?? 0)\n"
        }
        if !rows.isEmpty {try writer.write(contentsOf:Data(rows.utf8))}
    }
}
