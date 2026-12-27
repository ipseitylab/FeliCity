import Foundation
import simd

enum ResidentialPattern:String,Codable,CaseIterable,Sendable {
    case openStreet,housingCourt
}

/// One title, several buildings, a shared service loop and a separate garage.
/// The footprint includes the perimeter, entrances and rear fire lane.
struct HousingCourt:Sendable,Hashable {
    let edition:BuildingEdition
    var footprint:V2 {edition.choose([52,44],[74,68],[108,94])}
    var blocks:[V2] {
        switch edition {
        case .local:return [[-12,-7],[12,-7]]
        case .district:return [[-17,-18],[17,-18],[-17,7]]
        case .regional:return [[-25,-27],[25,-27],[-25,7],[25,7]]
        }
    }
    var buildings:Int {edition.choose(2,3,4)}
    var gateX:Float {edition.choose(8.5,9.6,11.2)}
    var garageX:Float {-footprint.x*0.5+4.15}
    var loopZ:Float {footprint.y*0.5-7.64}
    var passage:DriveLayout {
        var layout=DriveLayout(kind:.builtIn,half:footprint*0.5)
        layout.court=edition
        layout.splitAccess=true
        layout.portalX=garageX
        layout.portalZ=loopZ-5.18
        return layout
    }
    var siteCost:Int64 {edition.choose(248_000,483_000,774_000)}
    func construction(_ price:Int64)->Int64 {price*Int64(buildings)+siteCost}
}
extension Lot {
    var compound:HousingCourt? {
        guard pattern == .housingCourt,kind.primary == .residential,wing==nil,let edition else{return nil}
        return HousingCourt(edition:edition)
    }
    var blockCount:Int {compound?.buildings ?? 1}
}
extension BuildingAsset {
    func portrait(pattern:ResidentialPattern?)->String {
        guard pattern == .housingCourt,use.primary == .residential else{return id}
        let exterior=specialization?.target ?? use
        return "court-"+exterior.rawValue+"-"+edition.rawValue
    }
    func housingStyle(_ choice:ResidentialPattern)->HousingCourt? {
        choice == .housingCourt && use.primary == .residential ? HousingCourt(edition:edition):nil
    }
}
extension PlanningSelection {
    func housingStyle(_ use:Use)->ResidentialPattern? {
        pattern == .housingCourt && use.primary == .residential ? pattern:nil
    }
}
