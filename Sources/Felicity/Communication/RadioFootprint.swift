import simd
import Foundation

/// A cached propagation map. Each cell indexes only neighbouring masts.
/// Sector candidates and path losses change with terrain and construction,
/// while load and weather are evaluated on the municipal clock.
struct RadioFootprint:Sendable {
    struct Path:Sendable {
        let station:Int32
        let gain:Float
    }
    let stations:[Int]
    let terrain:UInt64
    private var bases=[Int:[Int]]()
    private var sites=[(point:V2,height:Float,kind:ExchangeNode,area:Set<Int>)]()
    // Keep the cached building paths immutable. Only the point samples
    // change between two radio updates.
    private var mobile=[Path](),starts=[Int32]()
    func start(_ i:Int)->Int32 {
        i<offsets.count ? offsets[i]:starts[i-offsets.count]
    }
    func path(_ offset:Int32)->Path {
        let n=Int(offset)
        return n<edges.count ? edges[n]:mobile[n-edges.count]
    }
    private var edges=[Path](),offsets=[Int32]()
    var bytes:Int {stations.count*8+edges.count*8+offsets.count*4}
    func paths(_ i:Int)->ArraySlice<Path> {
        edges[Int(offsets[i])..<Int(offsets[i+1])]
    }
    static func key(_ x:Int,_ z:Int)->Int {x+z*4096}
    static func bin(_ x:Float)->Int {Int(floor(x/384))}
    static func field(from a:V2,height:Float,kind:ExchangeNode,to b:V2,ground:Float,land:Land)->Float {
        let x=kind.profile,r=distance(a,b)
        guard r<=x.radius else{return 0}
        let z=r/x.radius
        var loss:Float=1
        if r>96 {
            for j in 1..<5 {
                let t=Float(j)/5
                let ray=mixF(height,ground+2.7,t)
                let ridge=land.h(lerp(a,b,t))-ray
                if ridge>0 {
                    let penalty:Float=switch kind {
                    case .voiceGSM:0.012
                    case .packetUMTS:0.021
                    case .urbanNR,.municipalWiFi:0.065
                    case .satelliteEarth:0.031
                    }
                    loss=min(loss,1/(1+ridge*penalty))
                }
            }
        }
        return loss*(1-0.74*z*z)
    }
    init(_ lots:[Lot],land:Land) {
        terrain=land.radioRevision
        stations=lots.indices.filter{lots[$0].kind == .telecom}
        if stations.isEmpty {return}
        for (j,i) in stations.enumerated() {
            let l=lots[i],p=l.center,kind=l.engineer.phone
            let r=kind.profile.radius
            sites.append((p,land.h(p)+kind.profile.height,kind,l.civic.serves))
            for z in Self.bin(p.y-r)...Self.bin(p.y+r) {
                for x in Self.bin(p.x-r)...Self.bin(p.x+r) {
                    let k=Self.key(x,z)
                    bases[k,default:[]].append(j)
                }
            }
        }
        offsets.reserveCapacity(lots.count+1)
        var built=[Path]()
        built.reserveCapacity(lots.count*4)
        var options=[(Path,Float)]()
        for l in lots {
            offsets.append(Int32(built.count))
            let b=l.center
            paths(b,district:l.district,penetration:1,land:land,options:&options,output:&built)
        }
        offsets.append(Int32(built.count))
        edges=built
    }

    mutating func sample(_ demand:MobileDemand,town:Town,land:Land) {
        guard !stations.isEmpty,!demand.groups.isEmpty else{return}
        var options=[(Path,Float)](),built=[Path]()
        let local=sites.contains{!$0.area.isEmpty}
        for g in demand.groups {
            let district=g.group == .audience || !local ? g.ward:town.jurisdiction(g.center,fallback:0)
            paths(g.center,district:district,penetration:g.penetration,land:land,options:&options,output:&built)
            starts.append(Int32(edges.count+built.count))
        }
        mobile=built
    }

    private func paths(_ b:V2,district:Int,penetration:Float,land:Land,
                       options:inout [(Path,Float)],output:inout [Path]) {
        guard let ids=bases[Self.key(Self.bin(b.x),Self.bin(b.y))] else{return}
        let ground=land.h(b)
        options.removeAll(keepingCapacity:true)
        for j in ids {
            let a=sites[j]
            if !a.area.isEmpty && !a.area.contains(district) {continue}
            let gain=Self.field(from:a.point,height:a.height,kind:a.kind,to:b,ground:ground,land:land)*penetration
            if gain<0.095 {continue}
            let scale:Float=switch a.kind {
            case .voiceGSM:0.14
            case .packetUMTS:0.51
            case .satelliteEarth:0.64
            case .urbanNR:1
            case .municipalWiFi:1.24
            }
            options.append((Path(station:Int32(j),gain:gain),scale*gain))
        }
        // Stable tie breaking is required when two masts cover the
        // same block. Reserve a voice slot even in a Wi-Fi hotspot.
        options.sort{$0.1==$1.1 ? $0.0.station<$1.0.station:$0.1>$1.1}
        var voices=0,packets=0
        for (option,_) in options {
            let kind=sites[Int(option.station)].kind
            if kind.data && packets<12 || kind.voice && voices<6 {
                output.append(option)
                if kind.data {packets+=1}
                if kind.voice {voices+=1}
            }
            if packets>=12 && voices>=6 {break}
        }
    }
}
