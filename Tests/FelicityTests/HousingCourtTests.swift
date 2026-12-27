import Foundation
import simd
import Testing
@testable import Felicity

struct HousingCourtTests {
    @Test func detectStreetFaceAndExcludeElevatedOrCoveredRoads()throws {
        let city=try CourtFixture.city()
        var network=try Network(city.plan,land:city.land)
        let shape=try #require(network.blockBoundary(at:[23,73],land:city.land))
        #expect(shape.valid && shape.area>50_000 && shape.area<85_000)
        let alternate=network.blockBoundary(at:[-122,-36],land:city.land)
        #expect(shape==alternate)
        let outside=network.blockBoundary(at:[215,0],land:city.land)
        let onStreet=network.blockBoundary(at:[0,122],land:city.land)
        #expect(outside==nil && onStreet==nil)
        for i in -6...6 {
            let a=Float(i)*30,b=a+30
            let key=Network.key([a+15,0])
            network.cells[key,default:[]].append(.init(road:700,i:i+7,a:[a,15,0],b:[b,15,0],half:6))
            network.cells[key+2048,default:[]].append(.init(road:701,i:i+7,a:[a,-9,32],b:[b,-9,32],half:6,covered:true))
        }
        let elevated=network.blockBoundary(at:[23,73],land:city.land)
        #expect(shape==elevated)
    }
    @Test func automaticEstatesUseTheWholeTitleAndPersist()throws {
        var city=try CourtFixture.city()
        let network=try Network(city.plan,land:city.land),roads=StreetGraph(city.plan,network)
        let polygon=try #require(network.blockBoundary(at:[8,18],land:city.land))
        let area=PlanningArea(id:4,outline:polygon,district:0,base:.apartment,edition:.district,pattern:.housingCourt)
        _=try city.town.regulate(area,land:city.land)
        CourtFixture.grow(&city,network:network,graph:roads)
        let lots=city.town.lots
        #expect(lots.count>=4)
        let plain=BuildingAsset(.apartment,.district)
        for l in lots {
            #expect(l.compound?.buildings==3)
            #expect(l.housing==3*plain.housing)
            #expect(l.footprint.x>plain.footprint.x*2)
            #expect(polygon.encloses(Plot(l)))
            #expect(!lots.contains{$0.id != l.id && Plot(l).overlaps(Plot($0))})
            let drive=l.drivePlan
            #expect(drive.through && drive.gates.count==3 && drive.court == .district)
            #expect(drive.gates.contains{$0.x==drive.mouthX})
            let layout=PropertyDrive(l,ground:4.3)
            var index=EstateIndex()
            index.connect(l,drive)
            for gate in drive.gates {
                let mouth=layout.project([gate.x,0,drive.d])
                #expect(index.mouth(mouth.plane,road:l.road,towards:layout.outward))
            }
        }
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let saved=try WorldFile.read(url)
        #expect(saved.town.regions.first?.pattern == .housingCourt)
        #expect(saved.town.lots.map(\.pattern)==lots.map(\.pattern))
    }
    @Test func allGateSizesFitWithoutDegenerateTriangles() {
        for edition in BuildingEdition.allCases {
            var l=BuildingAsset(.apartment,edition).makeLot()
            l.pattern = .housingCourt
            let asset=Exterior(BuildingForm(l,12))
            let v=asset.vertices,limit=l.footprint/2
            var degenerate=0,outside=0
            for i in stride(from:0,to:v.count,by:3) {
                let a=v[i].xyz3,b=v[i+1].xyz3,c=v[i+2].xyz3
                if length_squared(cross(b-a,c-a))<1e-12 {degenerate+=1}
                for p in [a,b,c] where simd_reduce_max(abs(p.plane)-limit)>0.077 {outside+=1}
            }
            #expect(degenerate==0)
            #expect(outside==0)
            #expect(asset.lamps.count>=6 && asset.trees.count>12)
        }
    }
}
