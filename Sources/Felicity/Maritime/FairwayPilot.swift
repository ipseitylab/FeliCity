import Foundation
import simd
import FelicityContracts

extension City {
    /// Try a small fan of straight and dogleg courses. The same survey that
    /// guards a hand-drawn line certifies every proposal and its final order.
    func suggestSailing(from dock:Wharf,slot:Int,net:Network)throws->HarborWork {
        guard let hull=dock.kind.hull,(0..<dock.slots).contains(slot) else{throw Violation("pickBerth")}
        let fleet=town.waterfront
        let start=dock.start(slot),axis=dock.axis
        let reach:Float=hull == .oceanCarrier ? HarborWork.directLength:hull.freight ? 530:420
        var shared:HarborWork?
        for scale:Float in [1,0.65,0.38] where reach*scale>max(55,hull.length*1.68) {
            for slope:Float in [0,0.46,-0.46,1,-1] {
                let end=start+(axis+perp(axis)*slope)*(reach*scale)
                guard ShippingLane.water(end,land)>=hull.minimumDepth else{continue}
                if !hull.freight && !fleet.canFish(end,land:land,weather:town.environment) {continue}
                let via=slope==0 ? [end]:[start+axis*(reach*scale*0.29),end]
                guard let work=try? routeShip(from:dock,via:via,net:net,slot:slot),
                      case let .line(_,ship?)=work else{continue}
                if !fleet.services.contains(where:{$0.id != ship.id && ship.overlaps($0)}) {return work}
                if shared==nil {shared=work}
            }
        }
        guard let shared else{throw Violation("portNoChannels")}
        return shared
    }
}

extension Harbor {
    func canFish(_ end:V2,land:Land,weather:Environment)->Bool {
        Self.habitat(end,land:land,weather:weather)>=0.09 &&
        !grounds.contains{distance($0.center,end)<310 && $0.biomass<52}
    }
}

extension Studio {
    func surveySailing(){
        guard let dock=pier else{return}
        do {
            let work=try city.suggestSailing(from:dock,slot:selectedDock,net:built.net)
            guard case let .line(_,ship?)=work else{return}
            abortPort()
            marine.proposal=HarborPreview(course:ship.course,price:work.price)
            harborFocus(ship.course.at(ship.course.length*0.5),range:ship.course.length*1.65)
        }catch{toast(local(error))}
    }

    /// Recheck a paused fairway after the water recovers, even with bills
    /// aboard. The geometry and the vessel's progress must stay unchanged.
    func resurveySailing(){
        guard let ship=chosenShip else{return}
        do {
            var lane=ship.course
            try lane.survey(ship.hull,land:city.land,net:built.net,harbor:city.town.waterfront,berth:ship.berth)
            guard lane.valid else{throw Violation("invalidRoute")}
            configureShip {
                $0.course=lane
                if $0.hold == .shallowChannel {$0.hold=nil}
            }
            toast("fairwayChecked")
        }catch{toast(local(error))}
    }
}
