import Foundation
import Testing
import simd
@testable import Felicity

@Suite(.serialized)
struct SchoolTests {
    let stages:[Use]=[.kindergarten,.school,.middleSchool,.seniorHigh]
    @Test func oneAddressPerSchoolAndExactModelBounds()throws {
        #expect(CampusKind.allCases.filter(\.academic).allSatisfy{[.artsInstitute,.polytechnic,.universityPark].contains($0)})
        for wing in CampusUnit.allCases {#expect(!wing.asset.use.daySchool)}
        for (i,kind) in stages.enumerated() {
            #expect(!Attachment.allCases.contains{$0.accepts(kind)})
            let layer=ServiceLayer.forSchool(kind)
            #expect(layer.stage?.rawValue==i)
            var seats=0
            for size in BuildingEdition.allCases {
                let asset=BuildingAsset(kind,size)
                let lot=asset.makeLot(born:-4)
                #expect(lot.teachingSeats>seats && lot.wing==nil)
                seats=lot.teachingSeats
                #expect(layer.source(lot))
                let form=Exterior(BuildingForm(asset))
                #expect(form.envelope.count>300 && form.features.count>150 && form.trim.count>144)
                var radius=V2.zero
                for v in form.vertices {
                    radius=simd_max(radius,abs(v.xyz3.plane))
                }
                #expect(simd_reduce_max(radius-asset.footprint*0.5)<0.16, "\(asset.id) \(radius)")
                if let site=asset.schoolSite {
                    #expect(kind != .kindergarten && size != .local)
                    #expect(abs(lot.drivePlan.aisle-site.ramp)<0.01)
                    #expect(abs(lot.drivePlan.portal-site.core.y-site.half.y*0.588)<0.01)
                }else {
                    #expect(kind == .kindergarten || size == .local)
                }
            }
        }
        #expect(BuildingAsset(.publicLibrary,.district).makeLot(born:0).teachingSeats==0)
    }
    @Test func frontageSurvivesRebuildAndReversedRoadDirection()throws {
        let ground=flatLab()
        for stage in [Use.school,.middleSchool,.seniorHigh] {
            let section=Section.preset(.avenue)
            let asset=BuildingAsset(stage,.regional)
            let depth=asset.footprint.y*0.5
            let center=depth+section.half+2.6
            let back=center+depth+5.1
            let school=asset.makeLot(at:[0,center],axis:[-1,0],road:1,born:-24)
            var town=Town(sandbox:true);town.lots=[school]
            var plan=Plan()
            try plan.make(.straight,[[410,back],[-410,back]],.preset(.street),ground)
            let rear=StreetGraph(plan,try Network(plan,land:ground))
            town.connect(rear)
            #expect(town.lots[0].road==0)
            for direction:Float in [-1,1] {
                var edited=plan
                try edited.make(.straight,[[-410*direction,0],[410*direction,0]],section,ground)
                let graph=StreetGraph(edited,try Network(edited,land:ground))
                town.connect(graph)
                let id=try #require(graph.address(town.lots[0]))
                #expect(abs(graph.nodes[id].xyz.z)<0.3 && town.lots[0].road==2)
                #expect(distance(graph.nodes[id].xyz.plane,school.center)>49)
            }
        }
    }
    @Test func actualRecordsAndService()throws {
        var city=try CampusInspection.build()
        let n=try Network(city.plan,land:city.land)
        let graph=StreetGraph(city.plan,n)
        // Start an admissions round, then check the persisted daily totals.
        city.town.hour+=((6-city.town.hour%24)+24)%24
        let ok=city.reconcilePeople(graph,advance:true)
        #expect(ok)
        let stats=try #require(city.town.schoolReport)
        let byID=Dictionary(uniqueKeysWithValues:city.town.lots.map{($0.id,$0)})
        var admitted=[Int:Int](),wrongAge=[Int](),bands=Array(repeating:0,count:5)
        for p in city.people {
            if p.years>=18 {bands[p.degree]+=1}
            guard let school=city.people.card(p.number)?.campus,school>0 else{continue}
            let id=Int(school)
            admitted[id,default:0]+=1
            if byID[id]?.teachingStage?.serves(p.years) != true {wrongAge.append(p.number)}
        }
        #expect(wrongAge.isEmpty)
        #expect(bands==stats.levels)
        for (j,k) in stages.enumerated() {
            let lot=try #require(city.town.lots.first{$0.kind==k})
            let p=lot.center+(lot.footprint*0.5-V2(repeating:0.5)).x*lot.tangent
            let idx=try #require(city.town.lot(at:p))
            #expect(city.town.lots[idx].id==lot.id)
            #expect(Plot(lot).contains(p))
            let tally=try #require(admitted[lot.id])
            #expect(tally>0 && tally<=lot.teachingSeats)
            #expect(lot.settlement?.enrolled==tally)
            #expect(Int(stats.admitted[j])==tally && stats.eligible[j]>=stats.admitted[j])
            #expect(city.town.services?.values.contains{$0.accessToSchools[j]>0.65}==true)
        }
        #expect(stats.universitySeats>0)
        #expect(TeachingStage.higher.coverage(24000,1)==1)
        #expect(TeachingStage.preschool.coverage(900,1)==0)
    }
    @Test func rotatedLargeParcelsAreNotMissed() {
        var l=BuildingAsset(.seniorHigh,.regional).makeLot(born:-3)
        l.center=[47,47];l.tangent=[1,0]
        let near=Plot(center:[183,47],axis:[1,0],half:[77,55])
        let parcels=ParcelIndex([l])
        #expect(parcels.overlaps(near,[l]))
        #expect(!parcels.overlaps(near,[l],excluding:l.id))
        #expect(!parcels.overlaps(.init(center:[208,47],axis:[1,0],half:[77,55]),[l]))
    }
}
