import Foundation
import simd

enum ProductionLine:String,Codable,CaseIterable,Sendable {
    case traditionalLine,precisionLine,electricLine
    var investment:Int64 {
        switch self {case .traditionalLine:0;case .precisionLine:293_000;case .electricLine:518_000}
    }
    // Relative direct aerosol, residue, sound and heat per batch. Electricity
    // generation has a separate physical location in the utility network.
    var multiplier:V4 {
        switch self {
        case .traditionalLine:V4(repeating:1)
        case .precisionLine:[0.54,0.46,0.69,0.68]
        case .electricLine:[0.12,0.22,0.46,0.39]
        }
    }
}
enum TreatmentUnit:String,Codable,CaseIterable,Sendable {
    case flueFilter,waterLoop,byproductRecovery,soundEnclosure
    var investment:Int64 {
        switch self {
        case .flueFilter:86_000
        case .waterLoop:132_000
        case .byproductRecovery:168_000
        case .soundEnclosure:52_000
        }
    }
    var daily:Int64 {
        switch self {
        case .flueFilter:4_100
        case .waterLoop:4_800
        case .byproductRecovery:5_950
        case .soundEnclosure:1_650
        }
    }
}
struct WorksProcess:Codable,Equatable,Sendable {
    var line:ProductionLine = .traditionalLine
    var units=Set<TreatmentUnit>()
    var investment:Int64 {line.investment+units.reduce(0){$0+$1.investment}}
    func price(after old:Self)->Int64 {
        if self==old {return 0}
        let lineCost=line==old.line ? 0:max(38_000,line.investment-old.line.investment/3)
        let removal=Int64(old.units.subtracting(units).count)*6_500
        return lineCost+removal+units.subtracting(old.units).reduce(0){$0+$1.investment}
    }
    var daily:Int64 {line.investment/53+units.reduce(0){$0+$1.daily}}
    var utilities:V3 {
        var demand:V3
        switch line {
        case .traditionalLine:demand=V3(repeating:1)
        case .precisionLine:demand=[0.83,0.86,1.37]
        case .electricLine:demand=[1.44,0.62,1.72]
        }
        if units.contains(.waterLoop){demand.y*=0.43;demand.x+=0.086}
        if units.contains(.byproductRecovery){demand.x+=0.056}
        if units.contains(.flueFilter){demand.x+=0.043}
        return demand
    }
    var intensity:V4 {
        var x=line.multiplier
        if units.contains(.flueFilter){x.x*=0.14}
        if units.contains(.waterLoop){x.y*=0.22}
        if units.contains(.byproductRecovery){x.y*=0.40;x.x*=0.81;x.w*=0.85}
        if units.contains(.soundEnclosure){x.z*=0.18}
        return x
    }
    func productivity(skills:Float)->Float {
        switch line {
        case .traditionalLine:return 1
        case .precisionLine:return 0.91+0.48*skills
        case .electricLine:return 0.81+0.71*skills
        }
    }
    var waste:Int {
        var kg=line == .traditionalLine ? 92:line == .precisionLine ? 68:49
        if units.contains(.flueFilter){kg+=7}
        return units.contains(.byproductRecovery) ? kg*32/100:kg
    }
    static let clean=Self(line:.electricLine,units:Set(TreatmentUnit.allCases))
}

extension Product {
    /// Ratios of direct local impact in simulation units, before equipment.
    /// Assembly and digital work may use substantial power without releasing
    /// process pollutants on this plot.
    var footprintFactors:V4 {
        switch self {
        case .gpuBoard:[0.11,0.28,0.29,0.93]
        case .gpuDesign,.cloudCompute,.foundationModel,.mobileSettlement,.researchService,.dataService,.aiService,.consulting,.marketData,.creativeIP,.researchReport,.policyAdvice,.soundtrack,.interactiveArt,.chipIP,.software,.media,.rooms,.connectivity,.banking,.recreation,.autoService:[0,0,0.18,0.43]
        case .electronics,.smartphone:[0,0,0.36,0.67]
        case .silicaWafer,.logicDie,.dramChip,.nandChip,.displayPanel:[0.19,0.47,0.41,1.12]
        case .computeModule,.opticalSensor,.vehicleControl,.flightElectronics,.orbitalSatellite,.medicalDevice:[0.04,0.12,0.36,0.59]
        case .airframe,.launchVehicle:[0.32,0.35,0.93,0.76]
        case .hullBlock,.marineDrive,.marineSystems,.merchantShip:[0.74,0.72,1.45,0.95]
        case .launchService:[0.43,0.22,1.4,0.67]
        case .novelDrug,.biologicDrug:[0.24,0.63,0.38,0.76]
        case .batteryPack,.microchip:[0.14,0.49,0.31,0.91]
        case .grain,.vegetables,.cotton:[0,0.21,0.21,0.13]
        case .fish,.timber:[0,0,0.36,0.21]
        case .livestock:[0.22,0.64,0.23,0.32]
        case .steel,.coal,.oil,.petrochemical:[1.32,1.21,1.24,1.49]
        case .ore,.stone,.concrete,.metal,.minerals:[0.93,0.77,1.45,0.95]
        case .flour,.bread,.preparedMeals,.food,.snacks,.beverage:[0.075,0.18,0.37,0.52]
        case .medicine,.chemicals,.plastic:[0.55,0.91,0.54,0.81]
        case .paper,.textiles:[0.14,0.82,0.76,0.51]
        case .electricCar,.autoParts,.vehicle,.furniture,.lumber:[0.18,0.17,0.95,0.69]
        }
    }
}
extension Generation {
    var footprintFactors:V4 {
        switch self {
        case .oilPlant:[1.27,0.89,0.87,1.23]
        case .coalPlant:[1.56,1.38,1.15,1.51]
        case .incineration:[0.69,0.77,0.83,1.24]
        case .gasTurbine:[0.32,0.05,0.78,1.03]
        case .nuclearPlant:[0,0,0.32,1.33]
        case .geothermal,.updraft,.oceanThermal:[0,0,0.13,0.31]
        case .hydroelectric,.windFarm:[0,0,0.41,0.04]
        case .photovoltaic:[0,0,0.01,0.03]
        }
    }
}
extension Lot {
    var process:WorksProcess {kind == .works ? equipment ?? WorksProcess():WorksProcess()}
    var processLoad:Float {
        guard active else{return 0}
        if kind == .power || kind == .wind || kind == .solar {
            return Float(engineer.capacity)/100
        }
        if kind == .port {return 0.25+0.75*min(1,Float(workers)/Float(max(jobs,1)))}
        guard kind == .works,workers>0,enterprise?.solvent != false else{return 0}
        let ceiling=Float(max(1,jobs))/11*Float(max(1,recipe.count))
        let use=enterprise.map{min(1.45,Float($0.manufactured)/ceiling)} ?? Float(workers)/Float(max(jobs,1))
        return max(0,use)
    }
    var rawProcessImpact:V4 {
        switch kind {
        case .power,.wind,.solar:return engineer.generator.footprintFactors
        case .port:return V4(0.39,0.11,1.12,0.43)
        case .works:
            var f=product.footprintFactors
            let relative=(industry?.pollution ?? 1)/sqrt(Float(max(1,level)))
            f.x*=relative;f.y*=relative
            return f
        default:return .zero
        }
    }
    var siteEmissions:V4 {
        let q=processLoad
        guard q>0 else{return .zero}
        let volume=Float(max(3,workers))*0.005
        let power=V4(0.025+volume*0.047,0.042,0.18+volume,0.24+volume)
        return power*rawProcessImpact*process.intensity*q
    }
    var worksWaste:Int {
        if kind != .works {return 21}
        let industrial=process.waste-21
        return 21+Int(Float(industrial)*min(1,processLoad))
    }
}
extension Town {
    mutating func refitIndustry(_ indices:[Int],process:WorksProcess)throws {
        let affected=Set(indices).filter{lots.indices.contains($0) && lots[$0].kind == .works && lots[$0].process != process}
        let cost=affected.reduce(Int64.zero){$0+process.price(after:lots[$1].process)}
        guard !affected.isEmpty else{return}
        try pay(cost)
        for i in affected {lots[i].equipment=process}
    }
}
