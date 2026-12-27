import Foundation
import simd

/// Gameplay profiles at 100% funding. Speed in Mb/s, backhaul in kb/s.
enum ExchangeNode:String,CaseIterable,Sendable,Codable {
    case voiceGSM,packetUMTS,urbanNR,satelliteEarth,municipalWiFi
    static let stations=Self.allCases
    var grade:BuildingEdition {
        switch self {
        case .voiceGSM,.municipalWiFi:.local
        case .satelliteEarth:.regional
        default:.district
        }
    }
    var usesFibre:Bool {self != .satelliteEarth}
    var voice:Bool {self != .municipalWiFi && self != .satelliteEarth}
    var data:Bool {self != .voiceGSM}
    var profile:RadioProfile {
        switch self {
        case .voiceGSM:.init(3250,4220,0,168,43,4.8,970000,11000,5)
        case .packetUMTS:.init(1740,2400,18,950,34,6.4,1320000,16200,7)
        case .urbanNR:.init(675,3600,950,9650,23,10.2,2170000,25100,10)
        case .satelliteEarth:.init(2490,1090,112,1710,12,22.4,4900000,53500,14)
        case .municipalWiFi:.init(146,175,280,1370,7,0.56,131000,2480,1)
        }
    }
}
struct RadioProfile:Sendable {
    let radius:Float,clients:Int,peak:Float,trunk:Int,height:Float,load:Float
    let build,daily:Int64
    let staff:Int
    init(_ metres:Float,_ users:Int,_ speed:Float,_ backhaul:Int,_ mast:Float,_ power:Float,_ cost:Int64,_ upkeep:Int64,_ jobs:Int) {
        radius=metres;clients=users;peak=speed;trunk=backhaul*1000;height=mast;load=power
        build=cost;daily=upkeep;staff=jobs
    }
}
