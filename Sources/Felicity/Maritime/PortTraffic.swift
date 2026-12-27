import simd

/// Build the selected port's ledger in one pass. Transferring custody
/// changes the bucket of a waybill, never the number of units in the port.
struct PortTraffic {
    struct Manifest {
        var bills=0
        var units=[SeaCustody:Int]()
        var products=[Product:Int]()
        var open:Int {units.reduce(0){$0+($1.key == .landed || $1.key == .sailed ? 0:$1.value)}}
        mutating func add(_ bill:Shipment,stage:SeaCustody){
            bills+=1
            units[stage,default:0]+=bill.amount
            products[bill.item,default:0]+=bill.amount
        }
    }
    let ships:[Sailing]
    var byShip=[Int:Manifest]()
    var total=Manifest()
    init(port:Int,harbor:Harbor,orders:[Shipment]){
        let docks=Set(harbor.parts.lazy.filter{$0.port==port}.map(\.id))
        ships=harbor.services.filter{docks.contains($0.berth)}.sorted{($0.berth,$0.bay)<($1.berth,$1.bay)}
        let ids=Set(ships.map(\.id))
        for bill in orders {
            guard let note=bill.sea,ids.contains(note.line) else{continue}
            total.add(bill,stage:note.stage)
            byShip[note.line,default:Manifest()].add(bill,stage:note.stage)
        }
    }
}

extension Sailing {
    var statusKey:String {
        if !enabled && !atSea && payload==0 && lifts==nil && (hold==nil || hold == .portIdle) {return "sailingPaused"}
        if let issue=course.blocked ?? hold {return issue.rawValue}
        if hull == .oceanCarrier,let apron,apron>0,stage == .sailingOut {return "leavingQuay"}
        if atTerminal && (apron ?? 0)<1 {return "approachingQuay"}
        return stage.rawValue
    }
    func statusKey(orders:PortTraffic.Manifest)->String {
        if statusKey=="sailingPaused" && orders.open>0 {return "finishingOrders"}
        return statusKey
    }
    var legProgress:Float {
        switch stage {
        case .sailingOut:distance/course.length
        case .sailingIn:1-distance/course.length
        case .seaWork:clamp(elapsed/(hull.freight ? 14:9),0,1)
        case .alongside:Float(payload)/Float(hull.load)
        }
    }
    func guidance(port:Lot,harbor:Harbor,orders:PortTraffic.Manifest)->String? {
        switch course.blocked ?? hold {
        case .terminalPower:return "shoreSupplyHelp"
        case .portIdle:
            if !enabled && orders.open==0 && payload==0 {return nil}
            if Harbor.output(port)<=0 {return "portStaffHelp"}
            if !enabled {return "sailingDraining"}
            return orders.units[.toPort] != nil ? "cargoOnRoad":"cargoSources"
        case .shipWeather:return "shelterHelp"
        case .portCongested:return "sharedFairway"
        case .fishRest:return "fishingHelp"
        case .berthFull:return hull == .seineBoat ? "coldStoreHelp":nil
        case .shipRepair:return harbor.has(.repairDock,at:port.id) ? "localRepair":"remoteRepair"
        case .shallowChannel:return "soundingHelp"
        case .spanHold:return "openSpanHelp"
        default:return !enabled && (atSea || orders.open>0 || payload>0) ? "sailingDraining":nil
        }
    }
}
