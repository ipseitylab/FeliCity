import Foundation
import Testing
import Metal
import simd
@testable import Felicity

@Suite(.serialized)
struct ParkRideTests {
    private func opened() throws -> (City, Int) {
        var city = try City.alder()
        let i = try #require(city.town.lots.firstIndex { $0.kind == .park })
        city.town.hour = 12
        city.town.environment.lockedWeather = .sunshine
        city.town.environment.temperature = 21
        city.town.environment.wet = 0
        city.town.environment.windspeed = 4
        let point = city.town.lots[i].center + city.town.lots[i].tangent*5
        city.town.lots[i].precinct = .amusement
        city.town.lots[i].reliability = 1
        try city.town.installRide(.balloonTrip, at: point, site: i, in: .amusement)
        return (city,i)
    }

    @Test func snappingRespectsParcelRotationAndHistory() throws {
        var (city,i) = try opened()
        var site = city.town.lots[i]
        let park = try #require(site.parkRide)
        #expect(park.valid && !park.northSouth)
        let anchor = park.anchors(site)
        #expect(abs(dot(anchor.entry-site.center,perp(site.tangent))) < 0.0001)
        #expect(abs(distance(anchor.entry,anchor.pad) - 4.32) < 0.001)
        site.tangent = perp(site.tangent)
        #expect(abs(dot(park.anchors(site).entry-site.center,perp(site.tangent))) < 0.001)
        #expect(ParkRide.snap(.parkLookout,in:site,at:site.center+100) == nil)
        var old = city.town.lots[i]
        old.parkRide = nil
        let edit = Edit(sites:[old],after:[city.town.lots[i]],balanceChange:0)
        _ = edit.apply(&city,reverse:true)
        #expect(city.town.lots[i].parkRide == nil)
        _ = edit.apply(&city,reverse:false)
        #expect(city.town.lots[i].parkRide == park)
        #expect(throws:(any Error).self) { try city.town.installRide(.teaGarden,at:site.center,site:i,in:.amusement) }
    }

    @MainActor @Test func attractionReceiptWeatherAndSave() throws {
        var (city,i) = try opened()
        let total = city.town.venueTickets()
        let ticket = try #require(city.town.market.rides?.first)
        let admissions = try #require(city.town.market.parks?[.amusement])
        #expect(ticket.state == .rideRunning && ticket.riders > 0)
        #expect(ticket.riders <= admissions.visitors && ticket.riders <= ticket.kind.seats)
        #expect(ticket.sales == Int64(ticket.riders * 2500))
        #expect(ticket.cost == city.town.market.rideCost && ticket.sales + admissions.receipts <= total)
        let start = try #require(city.balloonPosition(ticket))
        city.calendar.within = CityCalendar.units/2
        let cruise = try #require(city.balloonPosition(ticket))
        #expect(abs(cruise.y-start.y-76)<0.001)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer { try? FileManager.default.removeItem(at:file) }
        try WorldFile.write(city,to:file)
        let copy = try WorldFile.read(file)
        #expect(copy.town.lots[i].parkRide == city.town.lots[i].parkRide)
        #expect(copy.town.market.rides?.first == ticket && copy.balloonPosition(ticket) == cruise)
        city.town.environment.windspeed = 11
        _ = city.town.venueTickets()
        let hold = try #require(city.town.market.rides?.first)
        #expect(hold.state == .rideGale && hold.sales == 0 && city.balloonPosition(hold) == nil)
        city.town.environment.windspeed = 2
        city.town.lots[i].parkRide?.price = 100
        _ = city.town.venueTickets()
        #expect(city.town.market.rides?.first?.state == .rideIdle)
        city.town.lots[i].damaged = true
        _ = city.town.venueTickets()
        #expect(city.town.market.rides?.first?.state == .ridePaused)
    }

    @Test func meshLevelsAndDaylight() throws {
        let lod = ScenicBalloon.meshes.prefix(4)
        #expect(lod.count == 4 && lod[0].count < 3000)
        for pair in zip(lod,lod.dropFirst()) { #expect(pair.0.count > pair.1.count) }
        for vertices in ScenicBalloon.meshes {
            #expect(vertices.count%3 == 0)
            for j in stride(from:0,to:vertices.count,by:3) {
                let p = vertices[j].xyz3
                let normal = cross(vertices[j+1].xyz3-p,vertices[j+2].xyz3-p)
                #expect(length_squared(normal) > 1e-8)
            }
        }
        let words = try Words()
        for item in ParkRideKind.allCases {
            #expect(words.text(item.rawValue,false) != words.text(item.rawValue,true))
        }
        #expect(words.missing.isEmpty)
    }

    @MainActor @Test func parkFlightFrame() throws {
        guard let folder = ProcessInfo.processInfo.environment["FEL_PARK_CAPTURE"] else { return }
        var (city,_) = try opened()
        _ = city.town.venueTickets()
        let ticket = try #require(city.town.market.rides?.first)
        let world = try BuiltWorld(city)
        let device = try #require(MTLCreateSystemDefaultDevice())
        let camera = try FieldCamera(device,["Felicity","park",folder],width:1440,height:900)
        for (name,fraction) in [("boarding",0.0),("in-flight",0.50)] {
            city.calendar.within = Int(Double(CityCalendar.units)*fraction)
            let p = try #require(city.balloonPosition(ticket))
            let pose = Camera(focus:p+[0,9.2,0],yaw:0.55,pitch:0.23,range:43)
            try camera.take(name,city,world,pose)
        }
    }
}
