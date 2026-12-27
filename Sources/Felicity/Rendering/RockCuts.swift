import simd

/// Tile-local analytic cut volumes. Only approaches need cutting: the
/// untouched height field above the main bore still receives rain and trees.
/// The same data is applied to both terrain renderers and to proposed roads.
enum RockCuts {
    static func encode(_ roads:[Road],_ net:Network)->[V4] {
        var pages=[Int:[V4]]()
        for r in roads where r.hasTunnel {
            let p=net.fitted(r),radius=r.section.half+0.51
            for span in r.works ?? [] where span.form == .tunnel {
                var lo=span.start
                while lo<span.end {
                    var hi=lo+1
                    while hi<span.end && hi-lo<4 {
                        let a=(p[hi]-p[lo]).plane,b=(p[hi+1]-p[hi]).plane
                        if length_squared(a+b)>150 || dot(unit(a),unit(b))<0.9996 {break}
                        hi+=1
                    }
                    let front=distance(p[lo],p[span.start]),back=distance(p[hi],p[span.end])
                    if min(front,back)<radius+23 {
                        let a=p[lo],b=p[hi],ab=b-a
                        let base=V4(a,radius),dir=V4(ab,r.section.tunnelRoof)
                        RegionalGrid.pages(from:a.plane,to:b.plane,margin:radius+2,skipCore:false){key in
                            pages[key,default:[]].append(base);pages[key,default:[]].append(dir)
                        }
                    }
                    lo=hi
                }
            }
        }
        if pages.isEmpty{return []}
        var table=Array(repeating:V4.zero,count:RegionalGrid.mapPages*RegionalGrid.mapPages)
        for k in pages.keys.sorted(){
            let lines=pages[k]!
            var low=Float.infinity,high = -low
            for i in stride(from:0,to:lines.count,by:2) {
                let a=lines[i],b=lines[i+1]
                low=min(low,a.y+min(0,b.y)-2)
                high=max(high,a.y+max(0,b.y)+b.w+1)
            }
            table[k]=V4(Float(table.count/2),Float(lines.count/2),low,high)
            table.append(contentsOf:lines)
        }
        return table
    }
}
