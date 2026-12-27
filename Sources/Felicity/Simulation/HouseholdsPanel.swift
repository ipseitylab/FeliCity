import SwiftUI
import simd
import CivicCore

extension Population {
    /// Stable event codes written by FelRoll.record and retained in PHIS.
    static let eventKeys = [
        "lifeChange", "birthRecord", "migration", "graduated",
        "birthday", "placed", "retired", "fellIll",
        "gotWell", "lostLease", "resettled", "farePaid",
        "newWork", "movedHome", "rescuedPerson", "serviceVisit",
        "mealPaid", "parcelPaid", "courierPay", "talentRecord",
        "treatedInvoice", "admissionTicket", "flightTicket", "ownerDriverPay",
        "ownerDriverTax", "immigrationByAir", "ticketKerb", "ticketShoulder",
        "uniPaidFee", "uniStarted", "uniConferred", "uniNoDefence"
    ]

    static func eventKey(_ type: Int) -> String {
        eventKeys.indices.contains(type) ? eventKeys[type] : "lifeChange"
    }
}

extension Studio {
    func observe(_ id:Int) {
        guard let i=city.people.find(id) else{toast("unknownResident");return}
        let p=city.people[i]
        engineer.survey=nil;engineer.observed=id;engineer.query=String(id);siteID=p.home;trip=nil
        version+=1
    }
    func observeLot(_ p:V2){
        guard let i=city.town.lot(at:p,range:28) else{toast("noLot");return}
        let l=city.town.lots[i]
        guard let r=city.people.member(l.id,employed:l.residents==0) else{toast("unknownResident");return}
        observe(r.number)
    }
    func inspectPath(_ p:Resident,center:Bool,school:Bool=false) {
        guard let home=city.town.lots.first(where:{$0.id==p.home}) else{return}
        if center {jumpTo(home.center,range:240)}
        siteID=home.id
        let card=city.people.card(p.number)
        let destination = school || p.employer == 0 ? Int(card?.campus ?? 0) : p.employer
        let office=city.town.lots.first(where:{$0.id==destination}).flatMap{built.streets.address($0)}
        guard let a=built.streets.address(home),
              let b=office ?? city.town.metroWatch().teams.first(where:{$0.id==destination})?.door(built.streets) else{trip=nil;return}
        var choice=TravelProfile(user:.privateCar)
        choice.valuePerHour=max(600,Float(card?.income ?? 0)*0.12);choice.variation=0.06;choice.driverID=p.number
        choice.destinationFee=city.town.parkingPrice
        let closed=Set(city.town.incidents.keys).union(city.town.lift.filter{$0.value}.keys)
        trip=built.streets.drive(a,b,profile:choice,control:city.town.rules,usage:city.traffic.counts,
            wear:city.town.wear,closures:closed) ?? built.streets.footpath(a,b,rules:city.town.rules,cycle:false,closures:closed)
        if trip==nil{toast("noRoute")}
    }
}
extension HUD {
    func ledgerPair(_ name:String,_ cents:Int32)->some View {row(name,money(Int64(cents)))}
    func track(_ l:Lot)->some View {
        let staff=l.residents==0 || (s.engineer.worker && l.workers>0)
        let count=staff ? l.workers:l.residents
        let ordinal=min(s.engineer.person,max(0,count-1))
        return VStack(alignment:.leading,spacing:7){
            if count>0 {
                Divider();title(staff ? "staffRecord":"resident","person")
                if l.workers>0 && l.residents>0 {
                    check("staffRecord",staff){val in s.engineer.worker=val;s.engineer.person=0}
                }
                if count>1 {numeric("roster",ordinal+1,1...count){n in s.engineer.person=n-1}}
                if let p=s.city.people.member(l.id,index:ordinal,employed:staff) {
                    row("resident","#\(p.number)");row("age","\(p.years)")
                    row("health","\(p.fitness)%");row("degree",qualification(p))
                    row("incomeBal",money(p.savings));row("workplace",p.employer==0 ? "—":p.employer>=1_350_000_000 ? "\(t("metroScreening")) #\(p.employer-1_350_000_000)":"#\(p.employer)")
                    chip("openJournal",true){s.changeTool(.manage);s.page=5;s.observe(p.number)}
                }
            }
        }
    }
    @ViewBuilder func journal(_ p:Resident,_ a:FelCard)->some View {
        title("openJournal","person.text.rectangle")
        PanelRows {
            row("resident","#\(p.number)");row("family","#\(a.household)")
            row("age","\(p.years)");row("degree",qualification(p))
            row("health","\(p.fitness)%")
        }
        if let home=town.lots.first(where:{$0.id==p.home}){
            SenseStrip(s:s,values:town.experience(home).individual(p,card:a).values,district:home.district)
        }
        PanelRows {
            row("familyHome","#\(p.home)")
            row("workplace",p.employer==0 ? "—":p.employer>=1_350_000_000 ? "\(t("metroScreening")) #\(p.employer-1_350_000_000)":"#\(p.employer)")
            if a.flags&16 != 0 {row("fieldShift",t(a.flags&32 != 0 ? "ownerApp":"deliveryOnShift"),accent)}
            if a.campus>0 {
                let site=town.lots.first(where:{$0.id==a.campus})
                row("uniSchool",t(site?.wing?.unit.rawValue ?? site?.kind.rawValue ?? "uniSchool")+"  #\(a.campus)")
            }
            universityRecord(p,a)
            if a.flags&1>0 {row("lease",a.residence==p.home ? t("unhoused"):t("shelter"),.orange)}
            row("whereabouts",a.flags&2>0 ? t("onTheWay"):"#\(a.location)",accent)
            if let until=s.city.people.stayUntil(p.number),until>s.city.town.hour {
                row("visitDuration","\(until-s.city.town.hour) h",StudioPalette.amber)
            }
        }
        HStack{
            chip("goHome",true){s.inspectPath(p,center:true)}
            chip("inspectRoute",s.trip != nil){s.inspectPath(p,center:false)}
        }
        if let j=s.trip {
            row("travelTime",value(j.seconds,0)+" s")
            Text(j.roads.map{"#\($0)"}.joined(separator:" → ")).font(.caption).foregroundStyle(accent)
        }
        Divider()
        title("personalAccount","creditcard")
        PanelRows {
            ledgerPair("grossWage",a.income);ledgerPair("pension",a.pension);ledgerPair("benefits",a.welfare)
            ledgerPair("tax",a.tax);ledgerPair("lease",a.rent);ledgerPair("familyBills",a.utilities)
            ledgerPair("shopping",a.shopping);ledgerPair("dailyTravel",a.travel)
        }
        let cover=town.healthCover(p)
        if cover.policy == .publicInsurance {
            row(cover.subscriber.label,t("publicInsurance"),accent)
            row("ownPremium",preciseMoney(cover.premium.resident))
            row("coverRate",String(cover.covered)+"%")
        }
        row("incomeBal",money(p.savings),p.savings<0 ? .orange:accent)
        Divider();title("lifeEvents","clock.arrow.circlepath")
        let events=s.city.people.events(p.number)
        ForEach(events.indices,id:\.self){i in
            let event=events[i]
            let key=Population.eventKey(event.type)
            HStack{
                Text("\(t("dayShort")) \(event.day+1)").font(.system(size:10,design:.monospaced)).foregroundStyle(dim)
                Text(t(key));Spacer()
                if event.type==3 {Text("\(event.value+1) / 5")}
                if event.type==4 {Text("\(event.value)")}
                if event.type==28 {Text("₣ \(event.value)")}
                if event.type>=29, let degree=UniversityDegree(rawValue:event.value) {
                    Text(t(event.type == 30 ? degree.awardLabel : degree.label))
                }
            }
        }
    }
    var peoplePanel:some View{
        let p=s.city.people
        let id=s.engineer.observed ?? p.first?.number ?? 0
        let book=s.city.census.settlement ?? Accounts()
        return VStack(alignment:.leading,spacing:9){
            title("selectResident","magnifyingglass")
            HStack {
                TextField(t("citizenID"),text:$s.engineer.query)
                    .onSubmit{s.observe(Int(s.engineer.query) ?? 0)}
                icon("locateCitizen","magnifyingglass"){s.observe(Int(s.engineer.query) ?? 0)}
            }
            if let index=p.find(id),let a=p.card(id){
                journal(p[index],a)
            }else{Text(t("populationHint")).foregroundStyle(dim)}
            Divider();title("demographics","person.3")
            row("residents",p.count.formatted())
            workforcePanel
            PanelRows {
                row("newFaces",s.city.census.arrivals.formatted());row("leaving",s.city.census.departures.formatted())
                row("birthRecord",s.city.census.births.formatted());row("deathRecord",s.city.census.deaths.formatted())
                row("illness",s.city.census.sick.formatted());row("unhoused",book.unhoused.formatted())
                row("dailyUpdates",book.updated.formatted());row("visitIntent",book.trips.formatted())
                if let tuition=book.tuition {row("uniPaidFee",preciseMoney(tuition))}
                row("residual","\(book.residual) ¢",book.residual==0 ? accent:.orange)
            }
        }
    }
}
