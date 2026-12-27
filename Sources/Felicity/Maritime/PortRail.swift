import simd

/// The train carries the same bills as the ship. Additional bills ride only
/// if the direction and the unloading siding match the lead bill.
struct WagonLoad:Codable,Sendable,Equatable {
    let gantry:Int
    let waybills:[Int]
    let wagons:Int
    var valid:Bool {
        (1...1_000_000_000).contains(gantry) && (2...7).contains(wagons)
        && waybills.count<16 && waybills.allSatisfy{$0>0} && Set(waybills).count==waybills.count
    }
}
extension Move {
    var validWagons:Bool {
        guard let load=driver?.wagons else{return true}
        guard let lead=driver?.cargoID else{return false}
        return model == .freightLoco && line==0 && kind==3 && load.valid && !load.waybills.contains(lead)
    }
}
extension StreetGraph {
    func siding(near p:V2,within reach:Float,closures:Set<Int>)->Int? {
        let key=LaneTopology.key(p)
        let r=max(1,Int(ceil(reach/48)))
        var choice:Int?,best=reach*reach
        for y in -r...r {for x in -r...r {
            for i in lanes.coordinateIndex[key+x+4096*y] ?? [] {
                let n=nodes[i]
                guard styles[n.road]?.kind == .rail,!structures.contains(i),!junctions.contains(i),
                      !closures.contains(n.road) else{continue}
                let d=distance_squared(p,n.xyz.plane)
                if d<best || (d==best && i<(choice ?? .max)) {best=d;choice=i}
            }
        }}
        return choice
    }
}
extension Traffic {
    /// One shuttle occupies each gantry. If either railhead is cut off the
    /// normal freight fleet can pick up the order, without copying inventory.
    mutating func railTransfer(_ town:Town,graph g:StreetGraph,sites:[Int:Int],gates:[Int:OutsideLink],
                               closures:Set<Int>,quota:Int)->[(index:Int,vehicle:Int)] {
        guard let harbor=town.harbor,harbor.parts.contains(where:{$0.kind == .railGantry}) else{return []}
        let entries=town.exchange.incoming
        var result=[(index:Int,vehicle:Int)]()
        var freed=quota
        var reserved=Set(running.compactMap{$0.driver?.wagons?.gantry})
        var used=Set<Int>()
        for crane in harbor.parts where crane.kind == .railGantry && !reserved.contains(crane.id) {
            guard freed>0,let location=sites[crane.port] else{break}
            let port=town.lots[location]
            guard Harbor.output(port)>0,(port.delivery?.electric ?? 1)>0.27,
                  let rail=g.siding(near:crane.center,within:42,closures:closures) else{continue}
            var attempts=0
            for i in entries.indices {
                let f=entries[i]
                guard let ref=f.sea,ref.stage == .toPort || ref.stage == .landed,
                      f.status == .loading,f.vehicle==nil,f.amount<=420,
                      let id=f.serial,!used.contains(id),let gate=f.port.flatMap({gates[$0]}),
                      gate.enabled,gate.terminal==crane.port,
                      let index=sites[f.source==0 ? f.destination:f.source] else{continue}
                let factory=town.lots[index]
                guard factory.active,[Use.works,.warehouse,.station,.port,.tech,.postHub].contains(factory.kind),
                      let depot=g.siding(near:factory.center,within:107,closures:closures),
                      distance_squared(g.nodes[rail].xyz,g.nodes[depot].xyz)>160*160 else{continue}
                let a=f.source==0 ? rail:depot,b=f.source==0 ? depot:rail
                attempts+=1
                if attempts>6 {break}
                let profile=TravelProfile(user:.cargoRail,driverID:id,clock:simulationTime)
                guard let trip=g.drive(a,b,profile:profile,control:town.rules,usage:counts,wear:town.wear,closures:closures),
                      !trip.roads.isEmpty,trip.roads.allSatisfy({g.styles[$0]?.kind == .rail && !closures.contains($0)}) else{continue}
                var extra=[Int](),orders=[i],total=f.amount
                for j in entries.indices where j != i {
                    let next=entries[j]
                    guard next.source==f.source,next.destination==f.destination,next.port==f.port,
                          next.sea?.stage==ref.stage,next.status == .loading,next.vehicle==nil,
                          let other=next.serial,!used.contains(other),total+next.amount<=420 else{continue}
                    orders.append(j);extra.append(other);total+=next.amount
                    if orders.count>=16 {break}
                }
                let train=WagonLoad(gantry:crane.id,waybills:extra,wagons:clamp((total+59)/60,2,7))
                guard add(trip,origin:f.source,to:f.destination,kind:3,rate:23,color:0x347578,
                          shipment:id,model:.freightLoco,look:.civicTransit,body:.freightTrain),
                      let vehicle=running.last?.driver?.id else{continue}
                running[running.count-1].driver?.wagons=train
                for k in orders {result.append((k,vehicle))}
                reserved.insert(crane.id);used.insert(id);used.formUnion(extra)
                freed-=1;break
            }
        }
        return result
    }
}
