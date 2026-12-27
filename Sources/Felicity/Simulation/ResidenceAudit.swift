import Foundation
import simd

/// Read-only reconstruction of the measured housing constraints. Include
/// empty homes in all averages, otherwise abandoned districts disappear.
enum ResidenceAudit {
    static func run(_ file:URL)throws {
        let c=try WorldFile.read(file)
        let t=c.town,cs=c.census
        let homes=t.lots.filter{$0.housing>0}
        let supply=homes.reduce(0){$0+$1.housing}
        print(file.lastPathComponent,t.hour,"population",t.population,"capacity",supply,"arrivals",cs.arrivals,"departures",cs.departures,"births",cs.births,"deaths",cs.deaths)
        var table=[String:[Int]]()
        var low=0
        for l in homes {
            let v=l.delivery ?? Availability()
            let d=c.land.depth(l.center)
            let kind:String
            if l.damaged {kind="damaged"}
            else if !l.inService {kind="offline"}
            else if l.road==0 {kind="road"}
            else if d>0.10 {kind="flood"}
            else if v.water<0.963 || v.electric<0.963 {kind=v.water<v.electric ? "water":"energy"}
            else if l.quality<0.62 {kind="quality"}
            else {kind="stable"}
            var row=table[kind] ?? Array(repeating:0,count:10)
            row[0]+=1;row[1]+=l.housing;row[2]+=l.residents;row[3]+=l.housing-l.residents
            for (i,x) in [v.water,v.electric,d,l.quality,v.signal,l.reliability].enumerated(){
                row[4+i]+=Int(x*100)
            }
            table[kind]=row
            if kind != "stable" && low<4 {
                print("Sample",l.id,l.center,"d",d,"head",l.reliability,"n",l.residents,l.housing,"y",c.land.h(l.center));low+=1
            }
        }
        for key in table.keys.sorted(){
            let v=table[key]!
            print(key,"sites",v[0],"units",v[1],"occupied",v[2],"vacancy",v[3],"water,power,cm,q,radio,rate",v.suffix(6).map{$0/v[0]})
        }
        if let b=t.reports {
            for (i,a) in b.bands.enumerated() {
                print("Network",i,"capacity",a.capacity,"demand",a.requested,"used",a.used,"lost",a.lost,"imported",a.imported)
            }
            print("Overflow",b.overflow,"pumped",b.pumped,"discharged",b.discharged,"sewage",b.endingSewage)
        }
        let plants=t.lots.filter{$0.kind == .treatment}
        let taps=plants.compactMap{$0.engineer.tap}
        var byPoint=[V2:Int]()
        for p in taps {byPoint[p,default:0]+=1}
        let counts=Dictionary(grouping:plants,by:{$0.engineer.treatment}).mapValues{$0.count}
        print("Works",plants.count,"outfalls",taps.count,byPoint.count,"automatic",plants.filter{$0.engineer.automaticWater}.count,counts)
        print("Surface",c.land.outerWater.blocks.count,"m3",c.land.outerWater.volume,"tracer",c.land.outerWater.pollutant)
        for p in Array(taps.prefix(4))+Array(byPoint.keys.sorted{byPoint[$0]!>byPoint[$1]!}.prefix(4)){
            let d=c.land.depth(p)
            print("Outfall",byPoint[p]!,p,"h",c.land.h(p),"d",d,"level",c.land.h(p)+d,"tracer",c.land.fluid(p).w)
        }
        print("Climate",t.environment.temperature,t.environment.wet,t.environment.snow,"aquifer",t.environment.aquifer,"damaged",t.lots.filter{$0.damaged}.count)
    }
}
