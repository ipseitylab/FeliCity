import Testing
import simd
@testable import Felicity

@Suite(.serialized) struct TerminalAccessTests {
    static func verify(_ road:Road,in city:City,net:Network,graph:StreetGraph)throws {
        let deck=road.path[road.path.count/2]
        #expect(road.connector==nil && road.section.profile == .bridge)
        #expect(abs(deck.y-city.land.h(deck.plane)-0.32-TerminalAccess.rise)<0.02)
        #expect(Survey(road.path).grade<=road.section.designSlope*100)
        #expect(net.piers.contains{$0.road==road.id})
        #expect(net.byRoad[road.id]?.count==2)
        let start=try #require(graph.first[road.id])
        for i in [start,start+road.path.count-1] {
            let exit=try #require(graph.adjacency[i].first{$0.junction})
            let mid=start+road.path.count/2
            #expect(graph.route(exit.target,mid) != nil)
            #expect(graph.route(mid,exit.target) != nil)
            let other=graph.nodes[exit.target]
            #expect(graph.styles[other.road]?.profile != .bridge)
            #expect(abs(graph.nodes[i].xyz.y-other.xyz.y)<0.2)
        }
        let mark=net.editMark(deck.plane,plan:city.plan,land:city.land,level:.raisedRoad,magnet:2)
        #expect(mark?.road==road.id)
        var plan=city.plan
        let span=RoadRange(road.id,0,Chainage(road.path).length)
        let amendment=try plan.edit([span],mode:.replace,style:.preset(.avenue),land:city.land,net:net,town:city.town)
        let upgraded=try #require(plan.roads.first{$0.id==road.id})
        #expect(amendment.cost>0 && upgraded.section.lanes==4)
        #expect(upgraded.path==road.path && upgraded.works==road.works)
        #expect(upgraded.section.profile == .bridge && upgraded.section.elevation==road.section.elevation)
        let updated=try Network(plan,land:city.land)
        #expect(updated.byRoad[road.id]?.count==2)
        #expect(updated.piers.contains{$0.road==road.id})
    }

    @Test func existingStreetAndUpgrade()throws {
        let city=try StationInspection.junction()
        let net=try Network(city.plan,land:city.land)
        let decks=city.plan.roads.filter{$0.section.profile == .bridge}
        try #require(decks.count==1)
        try Self.verify(decks[0],in:city,net:net,graph:StreetGraph(city.plan,net))
        #expect(net.unsupported.isEmpty)
        #expect(net.crossings.allSatisfy{$0.clearance >= $0.required})
        var changed=city.plan
        let road=decks[0],s=Chainage(road.path).length/2
        let amendment=try changed.edit([RoadRange(road.id,s-68,s+68)],mode:.replace,style:.preset(.avenue),
                                       land:city.land,net:net,town:city.town)
        let preview=try Preview(city:city,next:changed,base:net,erase:false,amendment:amendment)
        #expect(preview.obstacle==nil)
        #expect(changed.roads.filter{$0.section.profile == .bridge}.count==3)
    }

    @Test func individualAirportHall()throws {
        var city=try City.start(sample:false)
        city.land.bed=Array(repeating:5,count:Land.count)
        city.land.water=WaterColumns(repeating:.zero)
        let axis=unit(V2(4,3)),n=perp(axis),curb=V2(100,50)
        let street=Section.preset(.avenue)
        try city.plan.make(.straight,[curb-axis*490,curb+axis*490],street,city.land)
        let half=CampusUnit.hubTerminal.dimensions/2
        let hall=Plot(center:curb-n*(half.y+street.half+2.67),axis:axis,half:half)
        let base=try Network(city.plan,land:city.land)
        let roads=try city.terminalApproach(hall,net:base,first:city.plan.nextID)
        try #require(roads.count==1)
        city.plan=try city.installing(roads)
        let net=try Network(city.plan,land:city.land)
        try Self.verify(roads[0],in:city,net:net,graph:StreetGraph(city.plan,net))
        #expect(!hall.obstructed(by:net))
    }

    @Test func metroAddedLastOnEmptySite()throws {
        var city=try City.start(sample:false)
        city.land.bed=Array(repeating:5,count:Land.count)
        city.land.water=WaterColumns(repeating:.zero)
        city.town=Town(sandbox:true)
        let net=try Network(city.plan,land:city.land)
        let fast=[-720,0,720].map{RailAnchor(point:[Float($0),0],tier:.atGrade,design:.highSpeedHall)}
        let rail=try TrackEngineer(land:city.land,lines:city.town.rapid,network:net,maxSpeed:300).design(fast)
        #expect(try city.withTerminalAccess(rail,net:net).accessRoads.isEmpty)
        try city.town.openRail(rail,color:0x336688)
        let subway=[-350,0,350].map{RailAnchor(point:[Float($0),110],tier:.subsurface,design:.glassHall)}
        let metro=try TrackEngineer(land:city.land,lines:city.town.rapid,network:net).design(subway)
        let project=try city.withTerminalAccess(metro,net:net)
        #expect(project.cost==metro.cost+project.accessRoads.reduce(0){$0+$1.construction})
        try #require(project.accessRoads.count==2)
        let prior=city
        try city.town.openRail(project,color:0x66aa88)
        city.plan=try city.installing(project.accessRoads)
        let built=try Network(city.plan,land:city.land)
        try Self.verify(project.accessRoads[1],in:city,net:built,graph:StreetGraph(city.plan,built))
        let other=try city.withTerminalAccess(metro,net:built)
        #expect(other.accessRoads.isEmpty)
        let edit=try prior.railEdit(city.town,roads:project.accessRoads)
        let balance=city.town.balance
        #expect(edit.apply(&city,reverse:true))
        #expect(city.plan==prior.plan && city.town.lines.count==1 && city.town.balance==prior.town.balance)
        #expect(edit.apply(&city,reverse:false))
        #expect(city.plan.roads==project.accessRoads && city.town.lines.count==2 && city.town.balance==balance)
    }
}
