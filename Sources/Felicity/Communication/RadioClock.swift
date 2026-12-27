import Foundation

extension City {
    static let radioInterval=30*CityCalendar.ticksPerSecond

    mutating func currentPhones()->MobileDemand {
        radio.demand(town,people:people,traffic:traffic,second:calendar.within/CityCalendar.ticksPerSecond)
    }

    /// A radio reading may change between utility settlements. Reuse the
    /// last electricity dispatch. No water, fuel, fees or payroll are posted.
    mutating func refreshMobile(_ graph:StreetGraph)throws {
        guard town.reports != nil,!town.lots.isEmpty else{return}
        let demand=currentPhones()
        _=town.coverage(graph)
        let layout:RadioFootprint
        if let old=town.services?.wireless,old.terrain==land.radioRevision {
            layout=old
        }else{
            layout=RadioFootprint(town.lots,land:land)
            town.services?.wireless=layout
        }
        let grid=graph.routing
        let lookup=town.lots.map{l in
            guard l.inService,l.born+3<=town.hour else{return -1}
            return grid.tap(l,graph:graph) ?? -1
        }
        var links=CellAllocation(town,layout:layout,grid:grid,lookup:lookup,land:land,demand:demand)
        var data=UtilityPass(grid)
        try links.settle(&data,grid:grid,town:&town,lookup:lookup)
        links.totals.sampledSecond=calendar.within/CityCalendar.ticksPerSecond
        for i in town.lots.indices {
            var v=town.lots[i].delivery ?? Availability()
            links.apply(i,hub:lookup[i],data:data,to:&v)
            town.lots[i].delivery=v
        }
        town.reports?[.telemetry]=data.audit
        town.reports?.connectivity=links.totals
        town.environment.bandwidth=Float(links.totals.onlineTotal)
    }

    mutating func loadRadio(_ graph:StreetGraph)throws {
        guard let report=town.reports,report.connectivity?.sampledSecond==nil else{return}
        try town.upgradeConnectivity(graph,land:land)
        try refreshMobile(graph)
    }
}

extension Town {
    var busyStation:Int? {
        var worst:Float=0,site:Int?
        let facilities=services?.facilities ?? []
        for i in facilities where lots.indices.contains(i) {
            let lot=lots[i]
            guard let m=lot.transmitter,m.congested else{continue}
            let risk=max(Float(m.requests)/Float(max(1,m.limit)),
                         Float(m.demandKbps ?? 0)/Float(max(1,m.budgetKbps ?? 1)),
                         1/max(0.001,m.backhaul))
            if risk>worst {worst=risk;site=lot.id}
        }
        return site
    }
}
