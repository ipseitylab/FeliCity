import Foundation
import Testing
import simd
@testable import Felicity

struct KerbLotTests {
    private func street() throws -> (City, Network, StreetGraph) {
        let land = flatLab()
        var plan=Plan()
        var style=Section.preset(.street)
        style.customize()
        style.parts=[Strip(.sidewalk,width:3.4),Strip(.parking),Strip(.drive,direction:-1),Strip(.drive),
                     Strip(.parking),Strip(.sidewalk,width:3.4)]
        try plan.make(.straight,[[-280,0],[280,0]],style,land)
        try plan.make(.straight,[[-124,-118],[-124,116]],.preset(.avenue),land)
        let network=try Network(plan,land:land)
        let c=City(land:land,plan:plan,town:Town(sandbox:true))
        return (c,network,StreetGraph(plan,network))
    }

    @Test func doorwayAndKerbShareMeasuredLayout() throws {
        var (c,n,g)=try street()
        try c.town.zone([60,-22],as:.apartment,in:0,net:n,streets:g,land:c.land,instant:true,edition:.district)
        let built=try Geometry(c,net:n)
        let spaces=ParkingIndex(graph:g,town:c.town,land:c.land)
        let onStreet=spaces.sites.filter {$0.kerb != nil}
        #expect(onStreet.count<g.curbs.sites.count && onStreet.count>100)
        var painted=Set<Int>()
        let clear=KerbExclusions(c.town,plots:built.cache.estates)
        KerbLot.visit(c.plan.roads[0],n) { item in
            if clear.permits(item.bank) {painted.insert(item.bank.base)}
        }
        #expect(Set(onStreet.map(\.base))==painted)
        #expect(built.verts.filter{Int($0.w)==0xd6d4c9}.count>=onStreet.count*36)
        for site in onStreet {
            let ref=try #require(site.kerb)
            #expect(!built.cache.estates.entrance(ref.edge,road:site.road,margin:3.3))
            #expect(abs(site.p.x+124)>9 && site.axis.x*site.p.z>0)
        }
        let row=onStreet.filter{$0.p.z<0}.sorted{$0.p.x<$1.p.x}
        for (a,b) in zip(row,row.dropFirst()) {#expect(b.p.x-a.p.x>6.39)}
    }

    @Test func moveStopReleasesReservationsAndLeavesOtherDriversAlone() throws {
        var (c,n,g)=try street()
        let row=g.curbs.sites.filter{$0.center.y>0 && abs($0.center.x-80)<14}
        #expect(row.count>=3)
        let far=try #require(g.curbs.sites.first(where:{$0.center.x>184 && $0.center.x<200}))
        let old=row[1]
        func parked(_ s:ParkingBank, owner:Int)->Parking {
            Parking(pose:V4(s.p,s.axis.x),attitude:V4(s.axis.y,0xb6b6b6,0,0),road:s.road,release:32,owner:owner,
                    address:s.at,model:.swiftback)
        }
        c.traffic.parked[old.base]=parked(old,owner:1)
        c.traffic.parked[far.base]=parked(far,owner:2)
        c.traffic.parkingLedger=GarageLedger()
        c.traffic.parkingLedger?.owners=[1:old.base,2:far.base]
        for i in [0,2] {
            let source=try #require(g.closest([i==0 ? -45:24,0])), s=row[i]
            let trip=try #require(g.route(source,s.at))
            let ok=c.traffic.add(trip,origin:1,to:2,kind:0,passenger:i+7,booking:s.book(0,to:2,privateAccess:false))
            try #require(ok)
        }
        c.traffic.running[1].driver?.dueAt=34
        c.traffic.separateDepartures()
        c.traffic.updateKerbs(c.town,g)
        #expect(c.traffic.running.count==1 && c.traffic.departures?.count==1 && c.traffic.parked.count==2)
        var bus=Line(id:1,mode:.bus,stops:[[-204,0],old.center,[240,0]])
        try bus.attachPosts(on:c.plan,network:n)
        c.town.lines=[bus]
        c.traffic.updateKerbs(c.town,g)
        #expect(c.traffic.running.isEmpty && c.traffic.departures?.isEmpty==true)
        #expect(c.traffic.garages.owners==[2:far.base])
        #expect(c.traffic.parked[old.base]==nil && c.traffic.parked[far.base] != nil)
        #expect(c.traffic.transfers?.filter{$0.releaseBay==true}.count==3)
        c.town.lines[0].enabled=false
        let reopened=ParkingIndex(graph:g,town:c.town)
        #expect(reopened.allKeys.contains(old.base))
    }
}

