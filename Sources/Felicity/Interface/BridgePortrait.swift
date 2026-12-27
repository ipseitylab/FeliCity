import SwiftUI

/// Schematic elevation in the engineering shelf. The underlying dimensions
/// are the same suggested span and clearance used by WaterDesign.
struct BridgePortrait:View {
    let bridge:WaterStructure
    var body:some View {
        Canvas{ctx,size in
            func p(_ x:CGFloat,_ y:CGFloat)->CGPoint{CGPoint(x:x*size.width,y:y*size.height)}
            func line(_ x:CGFloat,_ y:CGFloat,_ v:CGFloat,_ w:CGFloat,_ tint:Color,_ r:CGFloat) {
                var path=Path();path.move(to:p(x,y));path.addLine(to:p(v,w))
                ctx.stroke(path,with:.color(tint),style:.init(lineWidth:max(0.55,r*size.height),lineCap:.round))
            }
            let concrete=Color(red:0.78,green:0.85,blue:0.86)
            let cable=StudioPalette.amber
            let steel=swatch(0x728B9D)
            ctx.fill(Path(CGRect(x:0,y:size.height*0.83,width:size.width,height:size.height*0.17)),with:.color(swatch(0x316780)))
            for k in 0..<6 {
                let x=CGFloat(k)*0.18
                line(x,0.865,x+0.071,0.865,accent.opacity(0.54),0.012)
                line(x+0.13,0.914,x+0.19,0.914,accent.opacity(0.38),0.012)
            }
            let level:CGFloat=bridge == .localBeam ? 0.52:0.653
            for x:CGFloat in [0.185,0.815] {
                line(x,level,x,0.822,steel,0.061)
                line(x-0.022,0.816,x+0.022,0.816,concrete,0.061)
            }
            switch bridge {
            case .wireSuspension,.fanStayed:
                for x:CGFloat in [0.185,0.815] {line(x,0.12,x,0.72,concrete,0.037)}
                if bridge == .fanStayed {
                    for n in 1...8 {
                        let f=CGFloat(n)/8
                        for i:CGFloat in [-1,1] {
                            let x=0.5+0.315*i
                            line(x,0.16,x-f*0.304*i,level,cable,0.010)
                            line(x,0.16,x+f*0.17*i,level,cable.opacity(0.75),0.01)
                        }
                    }
                }else{
                    line(0,level,0.185,0.13,cable,0.018)
                    line(1,level,0.815,0.13,cable,0.018)
                }
            case .localBeam:
                for x:CGFloat in [0.40,0.60] {line(x,level,x,0.83,concrete,0.044)}
            default:break
            }
            if bridge == .wireSuspension || bridge == .tiedArch {
                let hanging=bridge == .wireSuspension
                var curve=Path()
                for k in 0...48 {
                    let f=CGFloat(k)/48,x=0.185+f*0.63
                    let sag=4*f*(1-f)
                    let y=hanging ? 0.13+0.36*sag:level-0.4*sag
                    if k==0 {curve.move(to:p(x,y))}else{curve.addLine(to:p(x,y))}
                    if k%3==0 {line(x,y,x,level,concrete.opacity(0.9),0.008)}
                }
                ctx.stroke(curve,with:.color(cable),lineWidth:size.height*(hanging ? 0.018:0.043))
            }
            line(0,level,1,level,steel,0.065)
            line(0,level-0.027,1,level-0.027,concrete,0.021)
            if bridge == .surveySpan {
                for y:CGFloat in [0.262,0.353,0.444] {line(0.5,y-0.026,0.5,y+0.026,accent,0.018)}
                line(0.417,0.31,0.5,0.18,accent,0.028);line(0.583,0.31,0.5,0.18,accent,0.028)
                line(0.417,0.42,0.5,0.55,accent,0.028);line(0.583,0.42,0.5,0.55,accent,0.028)
            }
        }.allowsHitTesting(false)
    }
}
