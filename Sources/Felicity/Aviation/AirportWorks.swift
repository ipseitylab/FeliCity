import simd
import Foundation
import FelicityContracts

/// Composite edit. The area, terrain, roads and wings are committed together
/// after their normal engineering checks. No cash or terrain changes leak out
/// if any individual component is rejected.
struct AirportWorks:Sendable {
    let city:City
    let streets:StreetGraph
    let network:Network
    let change:Edit
    let estate:Int

    init(_ bid:AirportEarthwork,in input:City,district:Int,previous:StreetGraph?=nil)throws {
        // Keep the large terrain and alignment temporaries off the call
        // stack while surveying terminal buildings on a background worker.
        try Task.checkCancellation()
        var (state,net,graph,id)=try Self.prepare(bid,in:input)
        try Task.checkCancellation()
        let layout=bid.layout
        let first=state.town.lots.count
        try Self.populate(&state,id,layout,district:district,network:net,streets:graph)
        guard let camp=state.town.estates.first(where:{$0.id==id}) else{throw Violation("invalidCampus")}
        let lots=Array(state.town.lots[first...])
        let buildings=layout.modules.reduce(0){$0+$1.unit.price}
        try state.town.pay(bid.total-buildings)
        try state.town.validateCampuses()
        try state.renew(graph,previous:previous,network:net)
        var edit=Edit(input.plan,state.plan)
        let soil=Edit(input.land,state.land)
        edit.exterior=soil.exterior;edit.grades=soil.grades
        edit.lots=([],lots,0)
        edit.development=EstateChange(old:nil,new:camp)
        edit.cashDelta=state.town.balance-input.town.balance
        city=state;network=net;streets=graph;change=edit;estate=id
    }

    // Keep these frames separate in optimized player builds as well as Debug.
    @inline(never)
    private static func prepare(_ bid:AirportEarthwork,in input:City)throws->(City,Network,StreetGraph,Int) {
        try bid.validate(input)
        let layout=bid.layout,area=layout.area
        guard input.town.unlimited || input.town.balance>=bid.total else{throw Violation("funds")}
        var state=input
        state.land=try bid.graded(input.land)
        for (a,b,style) in layout.roads {
            try state.plan.make(.straight,[a,b],style,state.land)
        }
        for deck in layout.viaducts {
            let road=deck.road(id:state.plan.nextID){state.land.h($0)+0.32}
            state.plan.roads.append(road)
            state.plan.nextID+=1
        }
        let net=try Network(state.plan,land:state.land)
        try state.surveyPorts(net)
        let graph=StreetGraph(state.plan,net)
        let id=try state.town.reserveCampus(.airPortCity,area,land:state.land)
        return (state,net,graph,id)
    }

    @inline(never)
    private static func populate(_ state:inout City,_ id:Int,_ layout:AirportPlan,district:Int,
                                 network:Network,streets:StreetGraph)throws {
        let project=try makeAirfield(&state,id,layout,network)
        var parcels=ParcelIndex(state.town.lots)
        for part in layout.modules {
            try Task.checkCancellation()
            let proposal=Self.proposal(part,in:project,city:state,net:network,streets:streets,index:parcels,district:district)
            guard proposal.valid else{throw Violation(proposal.issue ?? "invalidCampus")}
            guard dot(proposal.lot.tangent,part.axis)>0.985,distance(part.center,proposal.lot.center)<16 else{throw Violation("campusDrive")}
            try state.town.addWing(proposal)
            parcels.add(proposal.lot)
        }
    }
    @inline(never)
    private static func makeAirfield(_ state:inout City,_ id:Int,_ layout:AirportPlan,_ network:Network)throws->Campus {
        guard let i=state.town.campuses?.firstIndex(where:{$0.id==id}),var project=state.town.campuses?[i] else{throw Violation("invalidCampus")}
        var field=Airfield()
        for pavement in layout.segments {
            try Task.checkCancellation()
            let piece=try field.design(pavement.kind,from:pavement.a,to:pavement.b,in:project.area,
                                       land:state.land,net:network,lots:[],rail:state.town.rapid)
            field.pavements.append(piece);field.nextSurface+=1
        }
        field.survey()
        guard field.board.count==field.stands.count,Set(field.board.map(\.strip)).count==layout.size.count else{throw Violation("needTaxiway")}
        project.flights=field;state.town.campuses?[i]=project
        return project
    }

    private static func proposal(_ part:AirportPlan.Module,in project:Campus,city:City,net:Network,
                                 streets:StreetGraph,index:ParcelIndex,district:Int)->BuildingProposal {
        let survey=CampusSurvey(town:city.town,land:city.land,net:net,streets:streets,parcels:index,group:project)
        return survey.propose(part.curb,CampusPlacement(unit:part.unit,mode:.streetFront),district:district)
    }
    func stage(_ upload:CityUploader)throws->Assembly {
        let geo=try Geometry(city,net:network)
        return Assembly(state:city,world:BuiltWorld(network:network,geometry:geo,streets:streets),
                        scene:try upload.render(geo),change:change)
    }
}

extension AirportEarthwork {
    /// Scout from the camera focus. Compare natural relief before committing
    /// to a large survey. A suggestion never purchases or levels land.
    static func scout(size:AirportScale,angle:Int,near p:V2,in city:City)throws->Self {
        var list=[(score:Float,center:V2)]()
        let guide=AirportPlan(size:size,center:p,angle:angle)
        let axis=guide.axis,n=guide.normal
        let reach=size.extent
        let margin=abs(axis)*reach.x+abs(n)*reach.y
        let cell:Float=size == .metroField ? 1350:1010
        for j in -16...16 {
            try Task.checkCancellation()
            for i in -16...16 {
                let q=V2(Float(i),Float(j))*cell
                if simd_reduce_max(abs(q)+margin)>16360 {continue}
                var lo:Float=999,hi:Float=0
                terrain:for z in -3...3 {for x in -5...5 {
                    let u=q+axis*(Float(x)*reach.x/5)+n*(Float(z)*reach.y/3)
                    let y=city.land.h(u)
                    if y<0.65 || city.land.depth(u)>0.12 {lo = -1000;break terrain}
                    lo=min(lo,y);hi=max(hi,y)
                }}
                if lo>0 && hi-lo<141 {list.append(((hi-lo)+distance(q,p)/540,q))}
            }
        }
        list.sort{$0.score<$1.score}
        for item in list {
            try Task.checkCancellation()
            let proposal=AirportPlan(size:size,center:item.center,angle:angle)
            if let result=try? survey(proposal,city) {return result}
        }
        throw Violation("noAirportSite")
    }
}

