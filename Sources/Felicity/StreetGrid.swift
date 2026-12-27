import Foundation
import simd
import FelicityContracts

/// A reusable survey of straight frontages in the local coordinate system
/// of an arbitrary rotated grid. Paired one-way carriageways stay distinct.
struct GridFrontages {
    struct Existing {
        let lo,hi,lateral,half:Float
    }
    struct Row {
        let lateral:Float
        let covered:[Existing]
        func gaps(_ length:Float)->[ClosedRange<Float>] {
            var cursor:Float=0,result=[ClosedRange<Float>]()
            for old in covered {
                if old.hi<=cursor {continue}
                if old.lo>=length {break}
                if old.lo>cursor+0.25 {result.append(cursor...old.lo)}
                cursor=max(cursor,old.hi)
            }
            if cursor+0.25<length {result.append(cursor...length)}
            return result
        }
    }
    let rows:[Row]
    init(source:[Road],origin:V2,direction:V2,across:V2,span:Float,depth:Float,n:Int,profile:Section) {
        var survey=[Existing]()
        let pitch=depth/Float(n)
        for road in source where !road.ring && road.section.kind != .rail && road.section.kind != .slip &&
                    road.section.way == .both && road.section.profile != .bridge &&
                    profile.profile != .bridge && abs(road.section.elevation-profile.elevation)<1.2 {
            let p=road.path[0].plane-origin,q=road.path[road.path.count-1].plane-origin
            let m=dot(p,direction),k=dot(q,direction)
            let lo=min(m,k),hi=max(m,k)
            guard hi>0,lo<span,hi-lo>=4,abs(dot(p-q,across))<0.15 else{continue}
            let v=dot(p,across)
            let tolerance=min(pitch*0.34,(profile.half+road.section.half)*0.831)
            let row=(v/pitch).rounded()
            guard row>=0,row<=Float(n),abs(row*pitch-v)<tolerance,
                  road.path.allSatisfy({abs(dot($0.plane-origin,across)-v)<0.19}) else{continue}
            survey.append(Existing(lo:lo,hi:hi,lateral:v,half:road.section.half))
        }
        var result=[Row]()
        for i in 0...n {
            let request=Float(i)*pitch
            let candidates=survey.filter{entry in abs(entry.lateral-request)<min(pitch*0.34,(profile.half+entry.half)*0.831)}
            let target=candidates.min{abs($0.lateral-request)<abs($1.lateral-request)}?.lateral ?? request
            let same=candidates.filter{abs($0.lateral-target)<0.19}.sorted{$0.lo<$1.lo}
            result.append(Row(lateral:target,covered:same))
        }
        rows=result
    }
}
extension Plan {
    func gridPieces(from start:V2,width:V2,depth:V2,divisions n:Int,style:Section)throws->[[V2]] {
        let span=length(width),height=length(depth)
        let u=width/span,v=depth/height
        let rows=GridFrontages(source:roads,origin:start,direction:u,across:v,span:span,depth:height,n:n,profile:style)
        let cols=GridFrontages(source:roads,origin:start,direction:v,across:u,span:height,depth:span,n:n,profile:style)
        var pieces=[[V2]]()
        func include(_ row:GridFrontages.Row,_ along:V2,_ normal:V2,_ lo:Float,_ hi:Float) {
            let base=start+normal*row.lateral+along*lo
            var r=row
            if lo != 0 {
                r=GridFrontages.Row(lateral:row.lateral,covered:row.covered.map{
                    GridFrontages.Existing(lo:$0.lo-lo,hi:$0.hi-lo,lateral:$0.lateral,half:$0.half)
                })
            }
            for span in r.gaps(hi-lo) {
                pieces.append(Alignment.line(base+along*span.lowerBound,base+along*span.upperBound))
            }
        }
        for i in 0...n {
            if i>0 {
                for set in [rows,cols] {
                    let a=set.rows[i],b=set.rows[i-1]
                    let x=max(style.half,a.covered.map(\.half).max() ?? 0)
                    let y=max(style.half,b.covered.map(\.half).max() ?? 0)
                    if a.lateral-b.lateral<x+y+3 {throw Violation("tightGrid")}
                }
            }
            include(rows.rows[i],u,v,cols.rows[0].lateral,cols.rows[n].lateral)
            include(cols.rows[i],v,u,rows.rows[0].lateral,rows.rows[n].lateral)
        }
        guard !pieces.isEmpty else{throw Violation("roadOverlap")}
        return pieces
    }
}
