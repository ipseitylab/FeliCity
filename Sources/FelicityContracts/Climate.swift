import Foundation

/// First two letters of Köppen–Geiger. The third (summer heat) letter
/// is intentionally omitted. A map may explicitly opt into any regime.
public enum ClimateZone:String,CaseIterable,Codable,Sendable {
    case Af,Am,Aw,As
    case BW,BS
    case Cf,Cs,Cw
    case Df,Ds,Dw
    case ET,EF
    public enum Group:String,CaseIterable,Codable,Sendable {case A,B,C,D,E}
    public var group:Group {
        switch self {
        case .Af,.Am,.Aw,.As:.A
        case .BS,.BW:.B
        case .Cf,.Cs,.Cw:.C
        case .Df,.Ds,.Dw:.D
        case .ET,.EF:.E
        }
    }
    public static func estimate(latitude:Float,rainfall:Float)->Self {
        let y=abs(latitude)
        if y>=72 {return .EF}
        if y>=65 {return .ET}
        if rainfall<0.43 {return .BW}
        if rainfall<0.68 {return .BS}
        if y<24 {return rainfall>1.73 ? .Af:rainfall>1.25 ? .Am:.Aw}
        if y>=49 {return rainfall>1.03 ? .Df:.Dw}
        return rainfall>=1.22 ? .Cf:latitude<0 ? .Cs:.Cw
    }
}
extension MapManifest {
    public var effectiveClimate:ClimateZone {
        climate ?? .estimate(latitude:latitude,rainfall:rainfall)
    }
}
