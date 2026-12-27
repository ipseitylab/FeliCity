import Foundation
import simd

/// Fleet performance below is calibrated to Felicity's airport economy.
/// Old cases retain their wire names, stand access and prices.
enum Airliner:String,CaseIterable,Codable,Sendable {
    case regionalJet,passengerJet,freightJet
    case coastalJet,oceanJet,doubleDeckJet,pacificCargo,continentalCargo
    struct Specification:Sendable {
        let model:VehicleModel
        let length,span:Float
        let capacity:Int
        let runway,rotation:Float
        let tariff:Int64
        let range:Int
        init(_ m:VehicleModel,_ length:Float,_ span:Float,_ capacity:Int,_ runway:Float,_ rotation:Float,_ cost:Int64,_ range:Int){
            model=m;self.length=length;self.span=span;self.capacity=capacity
            self.runway=runway;self.rotation=rotation;tariff=cost;self.range=range
        }
    }
    var spec:Specification {
        switch self {
        case .regionalJet:.init(.tern78,27.6,27.14,78,730,62,139000,4300)
        case .passengerJet:.init(.heron180,38.4,35.76,180,1370,72,276500,7200)
        case .freightJet:.init(.atlasFreighter,49.6,51.28,1420,1850,78,411500,6500)
        case .coastalJet:.init(.lark186,38.91,35.78,186,1660,70,252000,5580)
        case .oceanJet:.init(.stratus296,62.81,60.12,296,2190,77,439000,14100)
        case .doubleDeckJet:.init(.aurora556,72.73,79.76,556,2820,81,718000,14900)
        case .pacificCargo:.init(.halcyonF,70.78,64.74,2220,2480,79,559000,8770)
        case .continentalCargo:.init(.titanF,70.89,71.82,2360,2630,82,612000,8240)
        }
    }
    var model:VehicleModel {spec.model}
    var length:Float {spec.length}
    var capacity:Int {spec.capacity}
    var runway:Float {spec.runway}
    var rotation:Float {spec.rotation}
    var cost:Int64 {spec.tariff}
    var cargo:Bool {self == .freightJet || self == .pacificCargo || self == .continentalCargo}
    var large:Bool {spec.span>56}
    var twoDecks:Bool {self == .doubleDeckJet}
    var folding:Bool {self == .continentalCargo}
    var standSpan:Float {folding ? 64.81:spec.span}
    var engines:Int {twoDecks ? 4:2}
    var requiredWidth:Float {standSpan+max(5,standSpan*0.116)}
    var requiredDepth:Float {
        switch self {
        case .regionalJet,.passengerJet,.freightJet:39
        default:length+8
        }
    }
    var designed:Bool {large || self == .coastalJet}
}
extension VehicleModel {
    var airliner:Airliner? {
        switch self {
        case .tern78:.regionalJet
        case .heron180:.passengerJet
        case .atlasFreighter:.freightJet
        case .lark186:.coastalJet
        case .stratus296:.oceanJet
        case .aurora556:.doubleDeckJet
        case .halcyonF:.pacificCargo
        case .titanF:.continentalCargo
        default:nil
        }
    }
}
extension Airside {
    func accepts(_ type:Airliner)->Bool {
        kind.stand && kind.freight==type.cargo && kind.width>=type.requiredWidth && span>=type.requiredDepth
    }
}
extension Airfield {
    func fits(_ type:Airliner,_ leg:GroundRoute)->Bool {
        guard leg.truck==type.cargo && leg.available>=type.runway else{return false}
        return pavements.first(where:{$0.id==leg.stand})?.accepts(type)==true
    }
}
