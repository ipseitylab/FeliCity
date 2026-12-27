import simd

extension TravelProfile {
    /// Route preferences are stable for a driver and day. An urgent hospital,
    /// school or work trip never becomes a pleasure drive by chance.
    mutating func preferences(_ person:Resident,_ origin:Lot,_ destination:Lot,
                              hour:Int,purpose:Int,leisure:Bool,queues:QueueSurvey?) {
        guard user == .privateCar else{return}
        let seed=person.number &* 577 &+ 461
        let prudence=hashF(seed)
        safetyWeight=0.82+0.74*prudence
        comfortWeight=0.6+1.42*hashF(seed &+ 9523)
        variation=0.035+0.121*hashF(seed &+ 2057)
        centsPerKilometer=6+10*hashF(seed &+ 177)
        if dynamic,let queues {occupation=queues.lanes;turnDelays=queues.delays}
        guard leisure,origin.id != person.employer,destination.id != person.employer,
              purpose != 2 && purpose != 5 && purpose != 6,person.fitness>35 else{return}
        let destinationType=destination.kind
        let outing:Bool
        switch destinationType {
        case .park,.leisure,.hotel,.stadium,.artMuseum,.scienceCentre,.operaHouse,.publicLibrary:outing=true
        case .hospital,.clinic,.school,.airport,.station,.college,.university:return
        default:outing=purpose==3 || purpose==4
        }
        let weekend=hour/24%7>=5,time=hour%24
        guard outing || (weekend && time>=10 && time<19) else{return}
        let peak=(7...9).contains(time) || (16...18).contains(time)
        let chance:Float=weekend ? 0.54:(peak ? 0.088:0.312)
        guard hashF(seed &+ (hour/24) &* 5861)<chance else{return}
        scenic=0.62+0.38*hashF(seed &+ 13331)
    }
}

extension Section {
    var viewQuality:Float {
        if profile == .tunnel || kind == .rail || kind == .slip {return 0}
        var value:Float=profile == .quay ? 0.75:profile == .bridge ? 0.54:0
        if trees {value+=0.42}
        if walk || custom && parts?.contains(where:{$0.kind == .sidewalk})==true {value+=0.11}
        if parts?.contains(where:{$0.kind == .green})==true {value+=0.18}
        if kind == .street {value+=0.16}
        if barrier {value*=0.3}
        return min(1,value)
    }
}

extension LaneTopology {
    /// Preference is a route-selection weight. It never discounts fuel,
    /// tolls, running time, or the congestion costs charged to the player.
    func scenicFactor(_ road:Int,_ profile:borrowing TravelProfile)->Float {
        if profile.scenic<=0 || profile.user != .privateCar {return 1}
        return 1-0.367*clamp(profile.scenic,0,1)*(trafficSettings[road]?.viewQuality ?? 0)
    }
}

extension DriveSearch {
    func withinLeisureBudget(_ baseline:Self)->Bool {
        meters<=baseline.meters*1.38+32 && seconds<=baseline.seconds*1.48+9
    }
}

