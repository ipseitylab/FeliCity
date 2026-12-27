import Foundation
import simd
import FelicityContracts

/// One lift always references the serial of an existing consignment. The
/// number of physical lifts, not elapsed calendar hours, gates the exchange.
struct ContainerLift:Sendable,Codable,Equatable {
    let order,track:Int
    let inbound:Bool
    var travel:Float=0
    static let cycle:Float=32
    var valid:Bool {order>0 && (0..<6).contains(track) && (0...Self.cycle).contains(travel)}
    var progress:Float {inbound ? Self.cycle-travel:travel}
    var lateral:Float {(Float(track)-2.5)*48}
    /// Local coordinates referenced to the seaward edge. The yard bridge,
    /// battery AGV and quay crane successively take the very same box.
    var agv:Float {mixF(-153,-33,smooth((progress-7)/14))}
    var box:V3 {
        let t=progress
        let x=agv-36*(1-smooth(t/7))+57*smooth((t-21)/11)
        let y:Float=1.67+10*pow(sin(.pi*min(1,t/7)),2)+29*smooth((t-21)/4)-17*smooth((t-28)/4)
        return [x,y,lateral]
    }
    var gear:String {progress<7 ? "yardCrane":progress<21 ? "driverlessTractor":"shipCrane"}
}
extension Wharf {
    func verifyDeepWater(_ land:Land)throws {
        let required=SeaHull.oceanCarrier.minimumDepth
        let side=perp(axis)
        // All berths, not just the central sounding. No free dredging or
        // silent clipping of inland hills when the terminal is purchased.
        for i in -47...47 {
            let p=edge+side*(25*Float(i))
            for r:Float in [4,24,49,85] where ShippingLane.water(p+axis*r,land)<required {throw Violation("deepApproach")}
            for k in 0...24 where land.h(p-axis*Float(k)*39.5)>origin.y+0.39 {throw Violation("yardRelief")}
        }
    }
}

extension Sailing {
    var atTerminal:Bool {hull == .oceanCarrier && stage == .alongside}
    func pose(_ dock:Wharf)->(point:V2,heading:V2){
        guard hull == .oceanCarrier,let apron,apron>0 else{return (position,direction)}
        let shift=smooth((apron-0.6)/0.4)
        let rotation=Float.pi*0.5*smooth(apron/0.6)
        let sign:Float=stage == .sailingOut ? 1:-1
        let d=dock.axis*sign*cos(rotation)+perp(dock.axis)*sin(rotation)
        let to=dock.apron(bay)+dock.axis*(hull.beam*0.5+4.8)
        return (lerp(dock.start(bay),to,shift),d)
    }
    mutating func apronStep(_ dt:Float)->Bool {
        guard hull == .oceanCarrier else{return false}
        if atTerminal {
            apron=min(1,(apron ?? 0)+dt/32)
            if var tasks=lifts,!tasks.isEmpty,let rate=handling,rate>0 {
                lifts=nil
                for i in tasks.indices {tasks[i].travel=min(ContainerLift.cycle,tasks[i].travel+dt*rate)}
                lifts=tasks
            }
            return true
        }
        if stage == .sailingOut,let apron,apron>0 {
            self.apron=max(0,apron-dt/32)
            return true
        }
        return false
    }
}

extension Harbor {
    /// Each berthing slot has six independent handling tracks. One task
    /// occupies a track until the receiving crane acknowledges the unit.
    mutating func transferContainers(_ s:inout Sailing,at port:Lot,efficiency:Float,commerce:inout Commerce)->Bool {
        guard s.atTerminal else{return true}
        let power=port.delivery?.electric ?? port.reliability
        let telemetry=port.delivery?.signal ?? port.reliability
        let rate=efficiency*min(1,min(power,0.24+telemetry))
        s.handling=rate<0.13 ? 0:rate
        guard (s.apron ?? 0)>=1 else{s.hold=nil;return false}
        guard rate>=0.13 else{s.hold = .terminalPower;return false}
        var moves=s.lifts ?? []
        s.lifts=nil
        if moves.contains(where:{$0.travel>=ContainerLift.cycle}) {
            for j in moves.indices.reversed() where moves[j].travel>=ContainerLift.cycle {
                let move=moves[j]
                guard let k=commerce.incoming.firstIndex(where:{$0.serial==move.order && $0.sea?.line==s.id}),
                      commerce.incoming[k].sea?.stage==(move.inbound ? SeaCustody.inboundHull:.yardLift)
                else{s.hold = .berthFull;s.lifts=moves;return false}
                let units=commerce.incoming[k].amount
                if move.inbound {
                    commerce.incoming[k].sea?.stage = .landed
                    commerce.incoming[k].state = .loading;commerce.incoming[k].progress=0
                    s.payload-=units;s.discharged+=units;records.imported+=units
                    unpostedFees+=Int64(units)*45
                }else{
                    commerce.incoming[k].sea?.stage = .outboundHull
                    s.payload+=units;s.loaded+=units
                }
                records.autoBoxes+=1
                moves.remove(at:j)
            }
        }
        if !s.deliveredHere && s.payload==0 {s.deliveredHere=true}
        let inbound = !s.deliveredHere
        // A stop order closes the booking desk, not the crane tracks.
        let consolidate=s.enabled && s.payload*100<s.hull.load*s.targetPercent
            && s.elapsed<s.departureDelay(efficiency)+Sailing.consolidationWindow
        if moves.count<6 && (inbound || consolidate || s.elapsed<Float(s.interval) || s.payload==0 && moves.isEmpty) {
            var taken=Set(moves.map(\.track)),ids=Set(moves.map(\.order))
            var room=s.hull.load-s.payload
            if !inbound {
                for c in commerce.incoming where c.sea?.line==s.id && c.sea?.stage == .yardLift {room-=c.amount}
            }
            for k in commerce.incoming.indices {
                let item=commerce.incoming[k]
                guard let note=item.sea,note.line==s.id,note.stage==(inbound ? .inboundHull:.quayside),
                      let serial=item.serial,!ids.contains(serial),inbound || item.amount<=room else{continue}
                guard let track=(0..<6).first(where:{!taken.contains($0)}) else{break}
                moves.append(ContainerLift(order:serial,track:track,inbound:inbound))
                taken.insert(track);ids.insert(serial)
                if !inbound {commerce.incoming[k].sea?.stage = .yardLift;room-=item.amount}
                if moves.count==6 {break}
            }
        }
        s.lifts=moves.isEmpty ? nil:moves
        if !moves.isEmpty || inbound {s.hold = .terminalWorking;return false}
        s.hold=nil
        return true
    }
    func verifyLifts(_ manifests:[Shipment])->Bool {
        var keys=Set<Int>()
        for s in services {
            guard (s.handling.map{(0...1).contains($0)} ?? true),(s.apron.map{(0...1).contains($0)} ?? true) else{return false}
            guard let lifts=s.lifts else{continue}
            guard s.atTerminal,Set(lifts.map(\.track)).count==lifts.count else{return false}
            var reserved=0
            for task in lifts {
                guard keys.insert(task.order).inserted,let bill=manifests.first(where:{$0.serial==task.order}),
                      let note=bill.sea,note.line==s.id,note.stage==(task.inbound ? .inboundHull:.yardLift),
                      task.inbound != s.deliveredHere else{return false}
                if !task.inbound {reserved+=bill.amount}
            }
            if s.payload+reserved>s.hull.load{return false}
        }
        return manifests.allSatisfy{$0.sea?.stage != .yardLift || keys.contains($0.serial ?? -1)}
    }
}
