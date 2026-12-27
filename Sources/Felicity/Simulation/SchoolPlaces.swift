import Foundation
import simd
import CivicCore

enum TeachingStage:Int,Sendable,CaseIterable {
    case preschool,primary,junior,senior,higher
    var title:String {
        switch self {
        case .preschool:"kindergarten"
        case .primary:"school"
        case .junior:"middleSchool"
        case .senior:"seniorHigh"
        case .higher:"university"
        }
    }
    var radius:Float {
        switch self {
        case .preschool:610
        case .primary:960
        case .junior:1560
        case .senior:2180
        case .higher:.infinity
        }
    }
    func serves(_ years:Int)->Bool {
        switch self {
        case .preschool:(3..<6).contains(years)
        case .primary:(6..<12).contains(years)
        case .junior:(12..<15).contains(years)
        case .senior:(15..<18).contains(years)
        // Postgraduates and working MBA candidates may return later in life.
        // Each programme applies its own prerequisites at admission.
        case .higher:years>=18
        }
    }
    func coverage(_ metres:Float,_ factor:Float)->Float {
        let t=metres/(radius*min(1.45,sqrt(factor)))
        return t<1 ? min(1,max(0.03,1.12-t*t*1.09)*min(1,factor)):0
    }
}
extension Lot {
    // Libraries and science centres improve local education but cannot
    // receive pupils. University labs belong to the higher stage.
    var teachingStage:TeachingStage? {
        if let wing {return wing.unit.seats>0 ? .higher:nil}
        switch kind {
        case .school:return .primary
        case .kindergarten:return .preschool
        case .middleSchool:return .junior
        case .seniorHigh:return .senior
        case .college,.university:return .higher
        default:return nil
        }
    }
    var teachingSeats:Int {
        if let wing {return wing.unit.seats > 0 ? wing.unit.seats + civic.count(.classroom) * 80 : 0}
        let scale=edition ?? .district
        let rooms:Int
        switch kind {
        case .kindergarten:rooms=scale.choose(3,6,10)
        case .school:rooms=scale.choose(6,12,24)
        case .seniorHigh:rooms=scale.choose(12,22,36)
        case .middleSchool:rooms=scale.choose(9,18,30)
        case .college:rooms=scale.choose(12,24,36)
        case .university:rooms=scale.choose(30,52,88)
        default:return 0
        }
        let seats=rooms*(kind == .kindergarten ? 23:kind == .school ? 32:kind.secondary ? 38:50)
        return seats+(level-1)*seats/10+civic.count(.classroom)*80
    }
}
struct SchoolOptions {
    var first=0,alternate=0
    private(set) var score:Float=0,backup:Float=0
    mutating func include(_ id:Int,_ value:Float) {
        if value>score {alternate=first;backup=score;first=id;score=value}
        else if value>backup {alternate=id;backup=value}
    }
}

/// The second choice must be a different institution. The registrar can
/// already route applicants among the wings of their first choice.
struct CollegeOptions {
    private var preferred = (school: 0, site: 0, score: Float.zero)
    private var backup = (school: 0, site: 0, score: Float.zero)
    var first: Int { preferred.site }
    var alternate: Int { backup.site }

    mutating func include(_ id: Int, institution: Int, value: Float) {
        if value > preferred.score {
            if preferred.school != institution { backup = preferred }
            preferred = (institution, id, value)
        } else if preferred.school != institution && value > backup.score {
            backup = (institution, id, value)
        }
    }
}

/// Compact, resident-weighted statistics. Values count actual adults,
/// not education supply, enrolments or workplace qualifications.
struct SchoolRecords:Codable,Equatable,Sendable {
    var bands:SIMD4<UInt16>
    var graduates:UInt16
    var electricOwners:UInt16?
    var eligible,admitted:SIMD4<UInt16>
    init(_ p:FelPlace) {
        func vector(_ a:(Int32,Int32,Int32,Int32))->SIMD4<UInt16> {
            [UInt16(clamping:a.0),UInt16(clamping:a.1),UInt16(clamping:a.2),UInt16(clamping:a.3)]
        }
        let b=p.educationBands
        bands=vector((b.0,b.1,b.2,b.3))
        graduates=UInt16(clamping:b.4)
        electricOwners=p.eBikes>0 ? UInt16(clamping:p.eBikes):nil
        eligible=vector(p.catchment);admitted=vector(p.admitted)
    }
    func restore(_ p:inout FelPlace) {
        p.catchment=(Int32(eligible.x),Int32(eligible.y),Int32(eligible.z),Int32(eligible.w))
        p.admitted=(Int32(admitted.x),Int32(admitted.y),Int32(admitted.z),Int32(admitted.w))
    }
    var adults:Int {Int(bands.x)+Int(bands.y)+Int(bands.z)+Int(bands.w)+Int(graduates)}
    var attainment:Float {
        let credit=Int(bands.y)+2*Int(bands.z)+3*Int(bands.w)+4*Int(graduates)
        return Float(credit)/Float(4*max(1,adults))
    }
}

/// Computed during the household settlement pass, not in the overlay.
struct SchoolCensus:Codable,Equatable,Sendable {
    var bands=SIMD4<Int32>.zero
    var graduates=0
    var eligible=SIMD4<Int32>.zero,admitted=SIMD4<Int32>.zero
    var enrolled=SIMD4<Int32>.zero,seats=SIMD4<Int32>.zero
    var university=0,universitySeats=0
    var adults:Int {Int(bands.x)+Int(bands.y)+Int(bands.z)+Int(bands.w)+graduates}
    var attained:Int {Int(bands.z)+Int(bands.w)+graduates}
    var levels:[Int] {[Int(bands.x),Int(bands.y),Int(bands.z),Int(bands.w),graduates]}
    mutating func count(_ p:FelPlace,stage:TeachingStage?) {
        if p.residents>0 {
            let a=p.educationBands,b=p.catchment,c=p.admitted
            bands &+= [a.0,a.1,a.2,a.3]
            graduates+=Int(a.4)
            eligible &+= [b.0,b.1,b.2,b.3]
            admitted &+= [c.0,c.1,c.2,c.3]
        }
        if let stage,p.places>0 {
            if stage == .higher {
                university+=Int(p.enrolled)
                universitySeats+=Int(p.places)
            } else {
                let i=stage.rawValue
                enrolled[i]+=p.enrolled;seats[i]+=p.places
            }
        }
    }
}
