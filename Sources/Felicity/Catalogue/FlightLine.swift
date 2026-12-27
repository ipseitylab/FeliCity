import Foundation
import simd
import Synchronization

/// The index of a stand survives dispatch, motion, a save and its return.
/// Number drone chargers first so adding a roof to a precinct cannot
/// reassign an aircraft already on patrol.
struct FlightLine:Sendable,Equatable {
    let duty:FleetDuty
    let chargers,helidecks:Int
    var count:Int {chargers+helidecks}
    func supports(_ model:VehicleModel)->Bool {
        if !duty.choices.contains(model){return false}
        return model.isDrone ? chargers>0 || helidecks>0:helidecks>0
    }
    func assigned(_ bay:Int,from models:[VehicleModel],shift:Int=0)->VehicleModel? {
        guard bay>=0,bay<count,!models.isEmpty else{return nil}
        let drone:VehicleModel=duty == .rescueAirDuty ? .waterDrone:.patrolQuad
        if bay<chargers {return models.contains(drone) ? drone:nil}
        var lift=models.filter{$0.isLift || $0.isRotor}
        if lift.contains(.attackRotor) {lift.removeAll{$0 == .rescueRotor}}
        if lift.contains(.suppressionLift) {lift.removeAll{$0 == .airLift}}
        if lift.isEmpty {return models.contains(drone) && chargers==0 ? drone:nil}
        return lift[(bay-chargers+max(0,shift))%lift.count]
    }
}
extension BuildingAsset {
    var flightLine:FlightLine {FlightLine(duty:airDuty,chargers:drones,helidecks:helidecks)}
}
extension Lot {
    var adaptedAirAsset:BuildingAsset? {
        switch kind {
        case .police,.policeHQ,.fireBase,.traumaBase:return asset ?? BuildingAsset(kind,.local)
        default:
            guard campus?.sockets[4] == .helipad else{return nil}
            return asset ?? BuildingAsset(kind,.local)
        }
    }
    var flightLine:FlightLine? {
        guard let a=adaptedAirAsset else{return nil}
        let pad=campus?.sockets[4] == .helipad
        return FlightLine(duty:a.airDuty,chargers:a.drones,helidecks:max(a.helidecks,pad ? 1:0))
    }
    func adaptedModel(_ asset:BuildingAsset,_ hour:Int)->(BuildingForm,Float,Float) {
        let legacy=edition==nil
        var target=self
        if legacy {target.edition=asset.edition}
        var form=BuildingForm(target,hour)
        // BuildingForm already uses the occupied floor count. Stretching it
        // again would also scale doors, storefronts and roof equipment.
        if kind == .garage {
            form.stalls=(parking ?? ParkingModule()).type
            if form.stalls == .parkingDeck {form.floors=level+3}
            return (form,1,1)
        }
        let scale=legacy ? min(0.985,21.65/max(asset.footprint.x,asset.footprint.y)):1
        return (form,scale,1)
    }

    /// Only the anchor points are cached, never a copy of the GPU mesh.
    /// An extension changes the key, including its supporting wing height.
    private static let deckCache=Mutex<[BuildingForm:[LandingCircle]]>([:])
    func landing(_ bay:Int,at level:Float)->V3 {
        let fallback=xyz(center,level+Float(kind.floors)*3.3+0.9)
        guard let a=adaptedAirAsset else{return fallback}
        let (form,scale,vertical)=adaptedModel(a,born+3)
        var stands=Self.deckCache.withLock{$0[form]}
        if stands==nil {
            let anchors=Exterior(form).stands
            Self.deckCache.withLock{table in
                if table.count>=256 {table.removeAll(keepingCapacity:true)}
                table[form]=anchors
            }
            stands=anchors
        }
        guard let stands,stands.indices.contains(bay) else{return fallback}
        let site=LibrarySite(self,level,height:0,scale:scale,y:vertical)
        return site.aircraftPosition(stands[bay])
    }
}
extension LibrarySite {
    func aircraftPosition(_ circle:LandingCircle)->V3 {
        world(circle.p)+V3(0,0.073,0)
    }
}
