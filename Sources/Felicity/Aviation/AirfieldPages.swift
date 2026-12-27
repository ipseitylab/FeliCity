import FelicityContracts
import Foundation

/// Long taxi routes, reservations and detailed flight tracks may not fit in
/// one archive block. Keep the parent once and stream bounded batches after it.
struct AirfieldPage:Codable {
    let campus,number,count,firstRoute,firstFlight:Int
    let routes:[GroundRoute]
    let sorties:[Sortie]
    static let routesPerPage=10,flightsPerPage=2
    static func extract(_ items:inout [Campus])->[AirfieldPage] {
        var result=[AirfieldPage]()
        for i in items.indices {
            guard let air=items[i].flights else{continue}
            let board=air.board.count,active=air.aircraft.count
            if board<=routesPerPage && active<=flightsPerPage {continue}
            let count=max((board+routesPerPage-1)/routesPerPage,(active+flightsPerPage-1)/flightsPerPage)
            items[i].flights?.board=[];items[i].flights?.aircraft=[]
            for j in 0..<count {
                let a=min(j*routesPerPage,board),b=min(j*flightsPerPage,active)
                result.append(Self(campus:i,number:j,count:count,firstRoute:a,firstFlight:b,
                    routes:Array(air.board[a..<min(board,a+routesPerPage)]),
                    sorties:Array(air.aircraft[b..<min(active,b+flightsPerPage)])))
            }
        }
        return result
    }
    func attach(to sites:inout [Campus],following prior:Self?)throws {
        guard sites.indices.contains(campus),let site=sites[campus].flights,
              (1...32).contains(count),(0..<count).contains(number),
              prior?.campus==campus ? (prior?.number==number-1 && prior?.count==count):
                (number==0 && (prior?.campus ?? -1)<campus && (prior?.final ?? true)),
              routes.count<=Self.routesPerPage,sorties.count<=Self.flightsPerPage,
              firstRoute==site.board.count,firstFlight==site.aircraft.count,
              firstRoute+routes.count<=Airfield.maxStands,firstFlight+sorties.count<=Airfield.maxActive,
              routes.allSatisfy(\.valid),sorties.allSatisfy(\.valid) else{throw Violation("invalidCampus")}
        sites[campus].flights?.board+=routes;sites[campus].flights?.aircraft+=sorties
        if final && !sites[campus].valid {throw Violation("invalidCampus")}
    }
    var final:Bool {number+1==count}
}

