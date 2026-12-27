import Foundation
import simd
import FelicityContracts

enum CampusKind:String,Codable,CaseIterable,Sendable {
    case medicalPark,polytechnic,artsInstitute,universityPark,airPortCity
    var academic:Bool {self == .polytechnic || self == .artsInstitute || self == .universityPark}
    var airport:Bool {self == .airPortCity}
    var color:Int {
        switch self {
        case .medicalPark:0x31c5ad
        case .polytechnic:0x4db1c8
        case .artsInstitute:0xde8490
        case .universityPark:0x9c92ef
        case .airPortCity:0x52a9eb
        }
    }
    var symbol:String {
        switch self {
        case .medicalPark:"cross.case.fill"
        case .polytechnic:"gearshape.2.fill"
        case .artsInstitute:"paintpalette.fill"
        case .universityPark:"graduationcap.fill"
        case .airPortCity:"airplane.departure"
        }
    }
    var precinct:Precinct {
        switch self {
        case .polytechnic:.tradeSchool
        case .artsInstitute:.artsCollege
        case .universityPark:.campus
        case .airPortCity:.airfield
        default:.unassigned
        }
    }
    var modules:[CampusUnit] {
        let shared:[CampusUnit]=[.motorCourt,.carPark,.gardenCourt,.railLink]
        switch self {
        case .medicalPark:return [.outpatientHall,.specialistClinic,.bedTower,.urgentCentre,.diagnosticLab,.medicalPad]+shared
        case .polytechnic,.artsInstitute,.universityPark:
            return [.rectorate,.facultyBlock,.workshopHall,.artsStudio,.labSchool,.readingRoom,.studyMuseum,.residenceHall,.varsityGround,.schoolGym]+shared
        case .airPortCity:return [.passengerTerminal,.hubTerminal,.cargoTerminal,.departurePier,.hubGallery,.airControl,.hangarBay,.layoverHotel]+shared
        }
    }
}
enum CampusUnit:String,Codable,CaseIterable,Sendable {
    case outpatientHall,specialistClinic,bedTower,urgentCentre,diagnosticLab,medicalPad
    case labSchool,readingRoom,schoolGym,residenceHall
    case rectorate,facultyBlock,workshopHall,artsStudio,studyMuseum,varsityGround
    case passengerTerminal,hubTerminal,cargoTerminal,departurePier,hubGallery,airControl,hangarBay,layoverHotel
    var headhouse:Bool {self == .passengerTerminal || self == .hubTerminal}
    var concourse:Bool {self == .departurePier || self == .hubGallery}
    case motorCourt,carPark,gardenCourt,railLink
    var department:Bool {self == .specialistClinic || self == .bedTower || self == .outpatientHall}
    var faculty:Bool {self == .facultyBlock || self == .labSchool || self == .artsStudio || self == .workshopHall}
    var asset:BuildingAsset {
        switch self {
        case .outpatientHall:return .init(.hospital,.regional)
        case .specialistClinic:return .init(.clinic,.district)
        case .bedTower:return .init(.hospital,.district)
        case .urgentCentre:return .init(.hospital,.local)
        case .diagnosticLab:return .init(.scienceCentre,.district)
        case .medicalPad:return .init(.traumaBase,.district)
        case .labSchool:return .init(.scienceCentre,.regional)
        case .readingRoom:return .init(.publicLibrary,.district)
        case .schoolGym:return .init(.stadium,.district,compactStadium:true)
        case .residenceHall:return .init(.affordable,.district)
        case .rectorate:return .init(.university,.regional)
        case .facultyBlock:return .init(.university,.district)
        case .workshopHall:return .init(.college,.district)
        case .artsStudio:return .init(.college,.regional)
        case .studyMuseum:return .init(.artMuseum,.regional)
        case .varsityGround:return .init(.stadium,.regional,compactStadium:true)
        case .passengerTerminal,.hubTerminal:return .init(.airport,.regional)
        case .cargoTerminal:return .init(.warehouse,.regional)
        case .departurePier,.hubGallery:return .init(.airport,.district)
        case .airControl:return .init(.airport,.local)
        case .hangarBay:return .init(.maintenance,.regional)
        case .layoverHotel:return .init(.hotel,.regional)
        case .motorCourt:return .init(.garage,.local)
        case .carPark:return .init(.garage,.district)
        case .gardenCourt:return .init(.park,.district)
        case .railLink:return .init(.station,.regional)
        }
    }
    var dimensions:V2 {
        switch self {
        case .outpatientHall:[56,44]
        case .specialistClinic:[32,27]
        case .bedTower:[40,32]
        case .urgentCentre:[38,30]
        case .diagnosticLab:[31,26]
        case .labSchool:[36,31]
        case .schoolGym:[48,37]
        case .residenceHall:[35,27]
        case .rectorate:[54,42]
        case .facultyBlock:[44,32]
        case .workshopHall:[45,36]
        case .artsStudio:[47,36]
        case .varsityGround:[92,74]
        case .passengerTerminal:[92,56]
        case .hubTerminal:[284,112]
        case .hubGallery:[208,62]
        case .cargoTerminal:[52,42]
        case .departurePier:[66,26]
        case .airControl:[21,23]
        case .hangarBay:[59,51]
        case .railLink:[39,25]
        default:asset.footprint
        }
    }
    var floorCount:Int{
        switch self{
        case .hubTerminal:4
        case .hubGallery:2
        case .bedTower:16
        case .outpatientHall:6
        case .urgentCentre,.passengerTerminal,.artsStudio:3
        case .specialistClinic,.diagnosticLab:5
        case .residenceHall:10
        case .airControl:12
        case .varsityGround,.schoolGym,.hangarBay,.cargoTerminal:1
        case .departurePier,.workshopHall:2
        case .rectorate:8
        case .facultyBlock:7
        case .labSchool:4
        case .railLink:2
        default:asset.floors
        }
    }
    var staff:Int {
        switch self {
        case .outpatientHall:226
        case .specialistClinic:56
        case .bedTower:108
        case .urgentCentre:84
        case .diagnosticLab:54
        case .residenceHall:15
        case .schoolGym:12
        case .labSchool:38
        case .rectorate:108
        case .facultyBlock:89
        case .workshopHall,.artsStudio:51
        case .airControl:32
        case .passengerTerminal:202
        case .hubTerminal:624
        case .hubGallery:158
        case .hangarBay:47
        default:asset.jobs
        }
    }
    var price:Int64 {
        let scale=dimensions.x*dimensions.y/(asset.footprint.x*asset.footprint.y)
        return max(275_000,Int64(Float(asset.price)*max(0.71,scale*0.9))/1000*1000)
    }
    var seats:Int {
        switch self {
        case .facultyBlock:1150
        case .artsStudio:525
        case .workshopHall:780
        case .labSchool:260
        case .rectorate:260
        default:0
        }
    }
    var beds:Int? {
        switch self {
        case .outpatientHall:48
        case .bedTower:228
        case .urgentCentre:39
        case .specialistClinic:18
        default:nil
        }
    }
    var shared:Bool {self == .motorCourt || self == .carPark || self == .gardenCourt || self == .medicalPad || self == .readingRoom || self == .studyMuseum || self == .layoverHotel}
}
struct CampusWing:Codable,Equatable,Sendable {
    let campus:Int
    var unit:CampusUnit
    var clinic:Specialty?
    var faculty:Subject?
    var approach:[V3]?
    var building:CampusUnit {unit}
    var performance:Int=100
    var valid:Bool {
        guard (1...999999).contains(campus),(20...220).contains(performance),
              unit.department==(clinic != nil),unit.faculty==(faculty != nil) else{return false}
        if let path=approach {
            guard (2...320).contains(path.count),path.allSatisfy({abs($0.x)<16384 && abs($0.z)<16384 && abs($0.y)<320}) else{return false}
            for (a,b) in zip(path,path.dropFirst()) where distance(a,b)>12 {return false}
        }
        return true
    }
}
struct Campus:Codable,Equatable,Sendable,Identifiable {
    let id:Int
    let kind:CampusKind
    let founded:Int
    var name:String?
    var area:Boundary
    var medicine:HealthSystem?
    var college:AcademicYear?
    var flights:Airfield?
    var reservations=[CampusVisit]()
    init(_ id:Int,_ kind:CampusKind,area:Boundary,hour:Int){
        self.id=id;self.kind=kind;self.area=area;founded=hour
        if kind == .medicalPark {medicine=HealthSystem()}
        if kind.academic {college=AcademicYear()}
        if kind.airport {flights=Airfield()}
    }
    var level:Int {medicine?.level ?? college?.level ?? flights?.level ?? 1}
    var center:V2 {(area.low+area.high)*0.5}
    var valid:Bool {
        (1...999999).contains(id) && (0...50_000_000).contains(founded) && (name?.utf8.count ?? 0)<=180 &&
        area.valid && area.area>=2500 && (medicine != nil)==(kind == .medicalPark) &&
        (college != nil)==kind.academic && (flights != nil)==kind.airport &&
        reservations.count<=2048 && reservations.allSatisfy(\.valid) && (medicine?.valid ?? true) && (college?.valid ?? true) && (flights?.valid(in:area) ?? true)
    }
    var bytes:Int {4096+area.ring.count*8+reservations.count*72+(medicine?.admissions.count ?? 0)*32+(flights?.bytes ?? 0)}
}
extension Town {
    var estates:[Campus] {get{campuses ?? []}set{campuses=newValue.isEmpty ? nil:newValue}}
    func members(_ group:Int)->[Lot] {lots.filter{$0.wing?.campus==group}}
    func validateCampuses()throws {
        let groups=estates
        guard groups.count<=128,groups.allSatisfy(\.valid),Set(groups.map(\.id)).count==groups.count else{throw Violation("invalidCampus")}
        let lookup=Dictionary(uniqueKeysWithValues:groups.map{($0.id,$0)})
        var count=[Int:Int]()
        for l in lots where l.wing != nil {
            guard let w=l.wing,w.valid,let c=lookup[w.campus],c.kind.modules.contains(w.unit),l.kind==w.unit.asset.use,
                  l.edition==w.unit.asset.edition,l.license==nil,Plot(l).corners.allSatisfy(c.area.contains) else{throw Violation("invalidCampus")}
            count[w.campus,default:0]+=1
        }
        guard count.values.allSatisfy({$0<=256}) else{throw Violation("capacity")}
        try validateWaybills()
    }
    mutating func reserveCampus(_ kind:CampusKind,_ area:Boundary,land:Land)throws->Int {
        guard estates.count<128,area.valid,area.area>=2500 else{throw Violation("campusBoundary")}
        guard area.within(land.territory) else{throw Violation("tileBoundary")}
        for other in estates where other.area.intersects(area) {throw Violation("otherCampus")}
        let id=(estates.map(\.id).max() ?? 0)+1
        guard id<1_000_000 else{throw Violation("capacity")}
        estates.append(Campus(id,kind,area:area,hour:hour));return id
    }
}
extension Boundary {
    func intersects(_ other:Boundary)->Bool {
        guard let a=ring.first,let b=other.ring.first,simd_reduce_max(low-other.high)<=0,simd_reduce_max(other.low-high)<=0 else{return false}
        if other.contains(a) || contains(b){return true}
        for i in ring.indices {
            for j in other.ring.indices where Self.intersects(ring[i],ring[(i+1)%ring.count],other.ring[j],other.ring[(j+1)%other.ring.count]) {return true}
        }
        return false
    }
    func encloses(_ p:Plot)->Bool{
        let points=p.corners
        guard points.allSatisfy(contains) else{return false}
        for i in ring.indices {
            for j in points.indices where Self.intersects(ring[i],ring[(i+1)%ring.count],points[j],points[(j+1)%4]) {return false}
        }
        return true
    }
}
