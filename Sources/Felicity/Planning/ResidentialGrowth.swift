import Foundation

extension Lot {
    /// Keep authored parcels, specialised licences, low-rise homes and
    /// groups of buildings at their designed capacity and silhouette.
    var canExpandHousing:Bool {
        guard edition != nil,license==nil,wing==nil,compound==nil,
              customization?.housing==nil,customization?.floors==nil,
              customization?.shell==nil,customization?.exterior==nil else{return false}
        switch kind {
        case .apartment,.mixed,.affordable,.tower,.eco:return true
        default:return false
        }
    }
    func expandedSize(_ base:Int)->Int {
        guard base>0,level>1,canExpandHousing else{return base}
        return (base*(100+6*(level-1))+50)/100
    }
    var occupiedFloors:Int {
        customization?.floors ?? expandedSize(appearance?.floors ?? kind.floors)
    }
    func readyToExpand(_ hour:Int,cover:Catchment,value:Float)->Bool {
        guard level<5,canExpandHousing,inService,customization?.levelLock != true,
              reliability>=0.85,quality>=0.6,residents*5>=standardHomes*4 else{return false}
        let age=(hour-born)/24
        guard age>=7*level,age%7==0 else{return false}
        let education=max(settlement?.schooling?.attainment ?? 0,cover.education*0.65)
        let tier=Float(level-1)
        return value>=0.48+0.10*tier && education>=0.20+0.10*tier
    }
}
