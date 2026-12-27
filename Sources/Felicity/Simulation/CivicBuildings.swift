import Foundation
import simd

enum Attachment:String,CaseIterable,Sendable,Codable {
    case vehicleBay,annex,helipad,classroom,playground,backupPower,silo,deck,solarRoof,switchRoom,patientWing
    var roof:Bool {self == .helipad || self == .solarRoof}
    var jobs:Int {
        switch self {
        case .annex,.patientWing:18
        case .classroom:8
        case .vehicleBay,.helipad:5
        case .silo,.switchRoom,.deck:2
        default:0
        }
    }
    var price:Int64 {
        switch self {
        case .patientWing:1_420_000
        case .helipad,.deck,.switchRoom:920_000
        case .playground,.solarRoof:375_000
        default:620_000
        }
    }
    func accepts(_ k:Use)->Bool {
        if k.daySchool {return false}
        switch self {
        case .classroom,.playground:return [.college,.university,.park,.welfareCenter].contains(k)
        case .patientWing:return [.clinic,.hospital,.traumaBase,.shelter].contains(k)
        case .helipad:return [.clinic,.hospital,.fire,.police,.disasterResponse,.shelter,.station,.port,.airport].contains(k)
        case .vehicleBay:return !k.jobsServed.isEmpty
        case .switchRoom:return [.telecom,.power,.transformer,.heating,.waterworks,.treatment].contains(k)
        case .silo:return [.works,.warehouse,.port,.power,.waterworks,.garbage,.postHub,.treatment,.airport].contains(k)
        case .deck:return k.category != 0
        default:return k.category==3 || [.hotel,.works,.warehouse].contains(k)
        }
    }
}
enum InternalUpgrade:String,Codable,Sendable,CaseIterable {
    case energyRetrofit,routeConsole,clinicalTeam,remoteClasses,refuseSorter,thermalStore,training
    var price:Int64 {self == .clinicalTeam ? 880_000:self == .training ? 265_000:510_000}
    func accepts(_ kind:Use)->Bool {
        switch self {
        case .energyRetrofit:return true
        case .routeConsole,.training:return !kind.jobsServed.isEmpty
        case .clinicalTeam:return [.hospital,.clinic,.traumaBase].contains(kind)
        case .remoteClasses:return [.school,.middleSchool,.seniorHigh,.college,.university].contains(kind)
        case .refuseSorter:return [.garbage,.servicePoint].contains(kind)
        case .thermalStore:return [.heating,.power,.hospital].contains(kind)
        }
    }
}
struct CivicBuilding:Codable,Hashable,Sendable {
    var sockets=[Int:Attachment]()
    var upgrades=Set<InternalUpgrade>()
    var serves=Set<Int>()
    var enabled=true
    var emergencyOnly=false
    var staff:Int{sockets.values.reduce(0){$0+$1.jobs}}
    var parking:Int {count(.deck)*24}
    var fleet:Int {count(.vehicleBay)*3}
    var buffer:Int {count(.silo)}
    func count(_ kind:Attachment)->Int{sockets.values.reduce(0){$0+($1==kind ? 1:0)}}
    var valid:Bool {
        sockets.count<=5 && sockets.allSatisfy{(0...4).contains($0.key) && ($0.key==4)==$0.value.roof}
            && serves.count<=128 && serves.allSatisfy{(0..<128).contains($0)}
    }
    func assign(_ area:Int)->Bool{serves.isEmpty || serves.contains(area)}
    func available(_ kind:Attachment)->Int? {
        if kind.roof{return sockets[4]==nil ? 4:nil}
        return (0..<4).first{sockets[$0]==nil}
    }
    var cost:Int64 {sockets.values.reduce(0){$0+$1.price/320}+upgrades.reduce(0){$0+$1.price/370}}
}
extension Lot {
    var civic:CivicBuilding {campus ?? CivicBuilding()}
    var beds:Int {
        let extra=civic.count(.patientWing)*42
        let beds:Int
        switch kind {
        case .hospital:beds=185
        case .clinic:beds=30
        case .shelter:beds=225
        case .evacuationHub:beds=615
        case .jail:beds=48
        case .prison:beds=245
        case .cemetery:beds=800
        case .welfareCenter:beds=94
        default:beds=0
        }
        if let value=wing?.unit.beds {return value+extra}
        let base=asset?.treatmentPlaces ?? (beds*(edition?.choose(65,100,156) ?? 100)/100)
        return base*level+extra
    }
    var efficiency:Float {
        let scale=(asset?.serviceScale ?? 1)*(Float(wing?.performance ?? 100)/100)
        guard let building=campus else{return scale}
        if !building.enabled{return 0}
        var efficiency:Float=1+Float(building.count(.annex))*0.22
        if building.upgrades.contains(.training){efficiency+=0.21}
        if building.upgrades.contains(.remoteClasses){efficiency+=0.35}
        if building.upgrades.contains(.clinicalTeam){efficiency+=0.25}
        if building.upgrades.contains(.routeConsole){efficiency+=0.10}
        if building.count(.switchRoom)>0 {efficiency+=0.22}
        if building.count(.classroom)>0 {efficiency+=0.34*Float(building.count(.classroom))}
        return min(3.6,efficiency*scale)
    }
    var inService:Bool {active && campus?.enabled != false}
    var serviceArea:Use {
        if leisureSite?.unique == true {return .park}
        if wing?.unit == .diagnosticLab {return .clinic}
        if let wing,wing.unit == .workshopHall || wing.unit == .artsStudio {return .university}
        if let wing,wing.unit == .labSchool {return .university}
        if wing?.unit == .airControl || wing?.unit == .hangarBay {return .maintenance}
        switch kind {
        case .artMuseum,.operaHouse:return .park
        case .publicLibrary:return .school
        case .scienceCentre:return .university
        case .hospital,.traumaBase:return .clinic
        case .fireBase,.forestWatch,.disasterResponse:return .fire
        case .policeHQ,.jail,.prison:return .police
        case .kindergarten,.middleSchool,.seniorHigh:return .school
        case .college:return .university
        case .welfareCenter,.evacuationHub:return .shelter
        case .postHub:return .post
        case .snowDepot:return .maintenance
        case .servicePoint:return .garbage
        case .taxiStand:return .station
        default:return kind
        }
    }
}
