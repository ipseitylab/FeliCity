import Foundation
import simd
import Testing
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct GovernanceTests {
    @Test func staffParkingUsesTheMarkedBays()throws {
        for kind in [Use.cityHall,.financeBureau,.prosecutorGeneral,.prosecutorOffice] {
            for asset in BuildingAsset(kind,.district).variants {
                let lot=asset.makeLot(),drive=PropertyDrive(lot,ground:0)
                let layout=drive.layout
                try #require(layout.kind == .civic && lot.spaces==layout.civicSpaces && lot.spaces>=10)
                #expect(layout.visibleParking && layout.gates.count==1)
                let curb=drive.project([layout.mouthX-3,layout.grade,layout.d+4.6])
                var used=Set<V3>()
                for i in 0..<lot.spaces {
                    let (p,axis)=layout.parking(i)
                    #expect(used.insert(p).inserted)
                    #expect(p.x>layout.w-DriveLayout.civicWidth && p.x<layout.w-2.6 && abs(p.z)<layout.d-4.8)
                    #expect(abs(p.x-layout.aisle)>5.9 && abs(axis.x)==1)
                    var inward=DriveTrail(drive,at:curb)
                    inward.inbound(drive.axis,i)
                    #expect(inward.points.last==drive.berth(i).position)
                    var outward=DriveTrail(drive,at:drive.berth(i).position)
                    outward.outbound(curb,drive.axis,i)
                    #expect(outward.points.last==curb && (outward.reverseEnd ?? 0)>0)
                    let points=inward.points+outward.points
                    let clear=points.allSatisfy { point in
                        let local=point-drive.base
                        return dot(local.plane,drive.axis)>layout.w-DriveLayout.civicWidth && dot(local.plane,drive.outward) > -layout.d &&
                            abs(dot(local.plane,drive.axis))<layout.w && local.y>0
                    }
                    #expect(clear)
                }
            }
        }
        let lab=try MotorLab([.cityHall,.financeBureau,.prosecutorGeneral,.prosecutorOffice],step:125)
        let index=ParkingIndex(graph:lab.graph,town:lab.city.town,land:lab.city.land)
        for l in lab.city.town.lots {
            let bank=try #require(index.byLot[l.id])
            let space=index.sites[bank].book(0,to:l.id,privateAccess:true)
            #expect(space.hide==false && space.price==0 && space.garage==l.id)
        }
    }

    @Test func oneCatalogueEntryPerInstitution() {
        for use in [Use.cityHall,.financeBureau,.prosecutorGeneral] {
            let asset=BuildingAsset(use,.district)
            #expect(BuildingAsset.catalogue.filter{$0.use==use}==[asset])
            #expect(asset.label==use.rawValue && asset.variants==[asset])
            #expect(BuildingEdition.allCases.allSatisfy{BuildingAsset(use,$0)==asset})
        }
    }

    @Test func constructionQuotasAndPrerequisite()throws {
        let lab=try MotorLab([]),land=lab.city.land
        let net=try Network(lab.city.plan,land:land)
        var town=lab.city.town
        func build(_ kind:Use,_ x:Float,_ edition:BuildingEdition?=nil)throws {
            try town.zone([x,4],as:kind,in:0,net:net,streets:lab.graph,land:land,edition:edition)
        }
        try build(.civicHall,-440)
        #expect(throws:Violation("cityHallRequired")){try build(.financeBureau,-210)}
        try build(.cityHall,-330)
        #expect(throws:Violation("institutionLimit")){try build(.cityHall,0,.regional)}
        #expect(throws:Violation("cityHallRequired")){try build(.financeBureau,-210)}
        town.hour+=3
        try build(.financeBureau,-210,.district)
        try build(.prosecutorGeneral,-100,.regional)
        try build(.prosecutorOffice,30)
        try build(.prosecutorOffice,135,.district)
        #expect(town.lots.count==6)
        let index=ParcelIndex(town.lots)
        for kind in [Use.cityHall,.financeBureau,.prosecutorGeneral] {
            let asset=BuildingAsset(kind,.local)
            let prior=try #require(town.lots.first{$0.kind==kind})
            let offer=town.proposal([300,5],asset:asset,district:0,net:net,streets:lab.graph,land:land,parcels:index)
            #expect(offer.issue=="institutionLimit")
            let move=town.proposal([300,5],asset:asset,district:0,net:net,streets:lab.graph,land:land,parcels:index,relocating:prior)
            #expect(move.valid && move.lot.id==prior.id)
            var copy=lab.city
            copy.town=town
            let edit=Edit(sites:[],after:[offer.lot],balanceChange:0)
            #expect(!edit.apply(&copy,reverse:false))
            #expect(copy.town.lots==town.lots)
            copy.town.lots.append(offer.lot)
            copy.town.nextID+=1
            #expect(throws:Violation("badFile")){try copy.town.validate()}
        }
        let bureau=try #require(town.lots.first{$0.kind == .financeBureau})
        var city=lab.city
        #expect(!Edit(sites:[],after:[bureau],balanceChange:0).apply(&city,reverse:false))
    }

    @Test func jointProcurementAndCaseReview()throws {
        let lab=try MotorLab([.cityHall,.financeBureau,.courthouse,.prosecutorGeneral,.prosecutorOffice,.retail],step:110)
        var town=lab.city.town
        var journal=CivicJournal()
        try town.occupancy(&journal)
        #expect(journal.maintenanceSavings>0)
        #expect(journal.maintenanceSavings*25<=journal.upkeep+journal.maintenanceSavings)
        var suspended=lab.city.town
        suspended.lots[0].reliability=0
        var full=CivicJournal()
        try suspended.occupancy(&full)
        #expect(full.maintenanceSavings==0)
        #expect(full.upkeep==journal.upkeep+journal.maintenanceSavings)
        town.recordOutlook(lab.graph)
        let services=try #require(town.business?.facilities)
        #expect(services.licensed>0)
        #expect(services.reviews>(services.centralReviews ?? 0)+(services.localReviews ?? 0))
        #expect(services.dailyHearings>services.hearings && services.dailyHearings<=services.hearings*1.25)
        var base=services
        base.centralReviews=nil
        base.localReviews=nil
        var queue=GovernanceOffice(filed:1_000_000),unassisted=queue
        queue.operate(services,hour:town.hour)
        unassisted.operate(base,hour:town.hour)
        #expect(queue.decided>unassisted.decided)
        town.lots[2].reliability=0
        town.recordOutlook(lab.graph)
        #expect(town.business?.facilities.dailyHearings==0)
    }

    @Test func foundingParcelsAreFreeAndStable()throws {
        let lab=try MotorLab([]),net=try Network(lab.city.plan,land:lab.city.land)
        var t=Town()
        let balance=t.balance
        try t.establishGovernment(near:.zero,network:net,streets:lab.graph,land:lab.city.land)
        let first=t.lots
        try t.establishGovernment(near:[100,0],network:net,streets:lab.graph,land:lab.city.land)
        #expect(t.lots==first && t.balance==balance)
        #expect(t.lots.map(\.kind)==[.cityHall,.financeBureau])
        #expect(t.cityHallEstablished && t.lots.allSatisfy{$0.born+3<=t.hour})
        #expect(!Plot(first[0]).overlaps(Plot(first[1])))
        try t.validate()
    }

    @Test func courtsServeAllWardsAndPoliceRemainLocal() throws {
        let lab=try MotorLab([.tower,.police,.courthouse,.office,.tower,.legalAid,.civicHall],step:104)
        var t=lab.city.town
        t.lots[1].campus=CivicBuilding(serves:[0])
        t.lots[2].campus=CivicBuilding(serves:[0])
        for i in [3,4] {t.lots[i].district=1}
        t.recordOutlook(lab.graph,advance:true)
        let courts=try #require(t.business)
        #expect(courts.city.court>0 && courts.facilities.courts==1 && courts.facilities.clinics==1)
        #expect(courts.districts[0].court==courts.districts[1].court)
        #expect(courts.districts[0].police>0 && courts.districts[1].police==0)
        #expect(courts.districts[0].law>courts.districts[1].law)
        let record=t.governance
        t.recordOutlook(lab.graph)
        #expect(t.governance==record)
        t.lots[2].campus?.enabled=false
        t.recordOutlook(lab.graph)
        let noCourt=try #require(t.business)
        #expect(noCourt.city.court==0 && noCourt.city.law<courts.city.law)
        #expect(noCourt.districts[1].law<courts.districts[1].law)
        #expect(noCourt.districts[0].police==courts.districts[0].police)
        t.lots[1].workers=0;t.lots[1].reliability=0
        t.recordOutlook(lab.graph)
        let dark=try #require(t.business)
        #expect(dark.districts[0].law<noCourt.districts[0].law)
        #expect(dark.districts[1].law==noCourt.districts[1].law)
        #expect(!ServiceLayer.police.source(t.lots[2]))
        t.lots[1].workers=9;t.lots[1].reliability=0.91
        t.lots[1].campus?.serves=[]
        t.recordOutlook(lab.graph)
        #expect((t.business?.districts[1].police ?? 0)>0)
    }
    @Test func companyAndHouseholdEffects()throws {
        let lab=try MotorLab([.apartment,.office,.works,.tower,.legalAid,.courthouse])
        var t=lab.city.town
        t.tax=10
        t.recordOutlook(lab.graph)
        let normal=try #require(t.business)
        let ordinary=try #require(t.outlook?.city.scores.values.x)
        t.tax=2;t.recordOutlook(lab.graph)
        let cuts=try #require(t.business)
        let loss=try #require(t.outlook?.city.scores.values.x)
        #expect(cuts.city.burden<normal.city.burden && cuts.city.score>normal.city.score)
        #expect(loss<ordinary)
        t.tax=10
        t.council=CouncilPolicy(insurance:InsuranceShares(patient:10,employer:50,government:40))
        t.recordOutlook(lab.graph)
        let insured=try #require(t.business)
        let benefit=try #require(t.outlook?.city.scores.values.x)
        #expect(insured.city.burden>normal.city.burden && benefit>ordinary)
        t.council?.talent = .talentWelcome;t.recordOutlook(lab.graph)
        #expect((t.business?.city.talent ?? 0)>insured.city.talent)
        let pp=try #require(t.business)
        t.fiscalPolicy=FiscalPolicy(corporate:[t.lots[1].product:35])
        t.recordOutlook(lab.graph)
        #expect((t.business?.city.burden ?? 0)>pp.city.burden)
        t.districts[1].health = .publicInsurance
        t.districts[1].insurance=InsuranceShares(patient:50,employer:10,government:40)
        t.lots[3].district=1
        t.recordOutlook(lab.graph)
        #expect((t.business?.city.socialCost ?? 1)<0.5)
        #expect(t.business?.districts[1].socialCost==0.1 && t.business?.valid==true)
    }
    @Test func civilIntakeMediationAndPersistence()throws {
        let lab=try MotorLab([.tower,.office,.courthouse,.legalAid,.civicHall])
        var c=lab.city
        c.town.lots[2].campus=CivicBuilding(enabled:false)
        c.town.lots[3].campus=CivicBuilding(enabled:false)
        for _ in 0..<40 {c.town.hour+=1;c.town.recordOutlook(lab.graph,advance:true)}
        let start=try #require(c.town.governance)
        #expect(start.backlog>0 && start.mediated==0 && start.decided==0)
        c.town.lots[3].campus?.enabled=true
        for _ in 0..<3 {c.town.hour+=1;c.town.recordOutlook(lab.graph,advance:true)}
        let aided=try #require(c.town.governance)
        #expect(aided.mediated>0 && aided.decided==0)
        c.town.lots[2].campus?.enabled=true;c.town.hour+=1
        c.town.recordOutlook(lab.graph,advance:true)
        let resumed=try #require(c.town.governance)
        #expect(resumed.valid && resumed.decided>0 && resumed.backlog<aided.backlog)
        let full=TradeConditions(lab.graph,c.town,households:true)
        c.town.lots[4].campus=CivicBuilding(enabled:false)
        c.town.recordOutlook(lab.graph)
        let idle=TradeConditions(lab.graph,c.town,households:true)
        #expect(full.registration>idle.registration)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        let loaded=try WorldFile.read(url)
        #expect(loaded.town.governance==resumed && loaded.town.business==c.town.business)
    }
    @Test func governanceModelsHaveDistinctExteriors() throws {
        var sizes=Set<Int>()
        for kind in [Use.courthouse,.civicHall,.legalAid,.cityHall,.financeBureau,.prosecutorGeneral,.prosecutorOffice] {
            #expect(kind.group == .governance)
            for asset in BuildingAsset(kind,.district).variants {
                let mesh=Exterior(BuildingForm(asset))
                #expect(mesh.count>5000 && mesh.features.count>200 && mesh.trim.count>500 && mesh.height>6)
                #expect(mesh.vertices.allSatisfy{$0.x.isFinite && $0.y.isFinite && $0.z.isFinite &&
                    abs($0.x)<mesh.w+0.36 && abs($0.z)<mesh.d+0.36})
                sizes.insert(mesh.count)
            }
        }
        #expect(sizes.count==15)
    }

    @Test(arguments: BuildingEdition.allCases)
    func civicFacadesAndServiceAccess(_ edition: BuildingEdition) throws {
        let policy = SpecialUse.policyInstitute
        let entries: [(BuildingAsset, String)] = [
            (BuildingAsset(.cityHall, edition), "市政府"),
            (BuildingAsset(.financeBureau, edition), "财政局"),
            (BuildingAsset(.prosecutorOffice, edition), "检察院"),
            (BuildingAsset(.prosecutorGeneral, edition), "总检察院"),
            (BuildingAsset(.courthouse, edition), "法院"),
            (BuildingAsset(.civicHall, edition), "政务厅"),
            (BuildingAsset(.legalAid, edition), "法律援助"),
            (BuildingAsset(policy.primary.principal, edition, branch: policy), "公共政策")
        ]
        for (asset, title) in entries where asset.edition==edition {
            let mesh = Exterior(BuildingForm(asset))
            let vertices = mesh.vertices
            let finishes = Set(vertices.map { Int($0.w) })
            #expect(finishes.isSuperset(of: [Finish.brass, Finish.limestone, Finish.beacon]))
            #expect(!mesh.lamps.isEmpty)
            var invalid = 0
            for tier in [mesh.envelope, mesh.features, mesh.trim] {
                try #require(tier.count.isMultiple(of: 3))
                for i in stride(from: 0, to: tier.count, by: 3) {
                    let a = tier[i].xyz3, b = tier[i+1].xyz3, c = tier[i+2].xyz3
                    let area = length_squared(cross(b-a, c-a))
                    let bounds = simd_max(abs(a.plane), simd_max(abs(b.plane), abs(c.plane)))
                    if !area.isFinite || area == 0 || simd_reduce_max(bounds-mesh.half) > 0.001 {
                        invalid += 1
                    }
                }
            }
            #expect(invalid == 0, "\(asset.id) degenerate or off parcel")
            let letters = mesh.trim.compactMap { v -> UInt16? in
                let code = Int(-v.w) - 512
                guard code >= 0, code >> 16 == SignLayout.bilingual.rawValue, code & 3 == 1 else {return nil}
                return StencilAtlas.letters[(code >> 2) & 1023]
            }
            let expected = (title + FacadeNames.english(title)).utf16.filter { $0 != 32 }
            #expect(letters == expected, "\(asset.id) bilingual caption")
            guard asset.use.governmentFacility else {continue}
            let drive = asset.makeLot().drivePlan
            let blocked = vertices.contains {
                $0.z > drive.portal && abs($0.x-drive.aisle) < drive.gateWidth/2
                    && $0.y > drive.grade + (drive.kind == .civic ? 0.025:0) && $0.y < drive.serviceHeight
            }
            #expect(!blocked, "\(asset.id) service entrance")
        }
    }
}
