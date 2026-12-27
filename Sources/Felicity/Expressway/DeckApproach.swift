import Foundation
import simd
import FelicityContracts

/// A flat crossing, a vertical transition, a constant gradient, and a
/// second transition that rejoins the original road at its own grade.
/// The two arms have separate run lengths, especially on hillsides.
struct DeckApproach {
    let crest,length,transition,gradient,exit:Float

    func level(_ metres:Float)->Float {
        let d=clamp(metres,0,length)
        if d<transition {return crest+gradient*d*d/(2*transition)}
        let last=max(0,d-(length-transition))
        return crest+gradient*(d-transition*0.5)+(exit-gradient)*last*last/(2*transition)
    }
    static func fit(_ arm:InterchangeSite.Leg,axis:Chainage,crest:Float,flat:Float,
                    reach:Float,maxGrade:Float)throws->Self {
        let length=min(reach,arm.space)-flat
        let rise=crest-arm.level
        guard rise>=6.2,length>42 else{throw Violation("hubShort")}
        let sign=Float(arm.id.along)
        let minimum=rise/(0.84*maxGrade)
        let usual=min(length,max(minimum*1.35,minimum+27))
        var distance=usual
        func evaluate(_ d:Float)->Self? {
            let end=arm.station+sign*(flat+d)
            let y=axis.point(end).y
            let exit=(axis.point(end+sign*2).y-axis.point(end-sign*2).y)/4
            let transition=min(58,d*0.16)
            let slope=(y-crest-transition*0.5*exit)/(d-transition)
            guard abs(slope)<=maxGrade+0.00005,abs(exit)<=maxGrade+0.00005 else{return nil}
            return DeckApproach(crest:crest,length:d,transition:transition,gradient:slope,exit:exit)
        }
        while true {
            if let candidate=evaluate(distance) {return candidate}
            if distance>=length {break}
            distance=min(length,distance+max(9,distance*0.08))
        }
        // A crest or a dip farther along the approach can make a
        // shorter tie-in possible even when the farthest one is too steep.
        distance=usual-9
        while distance>=max(48,minimum*0.48) {
            if let candidate=evaluate(distance) {return candidate}
            distance-=9
        }
        throw Violation("hubShort")
    }
}
