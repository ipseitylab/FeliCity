import SwiftUI

/// Schematic only. Shaded crossings distinguish a flyover from a junction.
struct TransferPortrait:View {
    let transfer:CrossDesign
    var body:some View {
        Canvas{ ctx,size in
            let radius=min(size.height,size.width)
            ctx.translateBy(x:size.width/2,y:size.height/2)
            ctx.scaleBy(x:radius/104,y:radius/104)
            ctx.rotate(by:.degrees(-17))
            func deck(_ p:Path,_ color:Color,_ weight:CGFloat) {
                ctx.stroke(p,with:.color(.black.opacity(0.65)),lineWidth:weight+2.3)
                ctx.stroke(p,with:.color(color),lineWidth:weight)
            }
            for i in 0..<2 {
                var path=Path()
                path.move(to:CGPoint(x:-104,y:0));path.addLine(to:CGPoint(x:104,y:0))
                deck(path,i==0 ? Color(white:0.72):Color(white:0.96),10)
                ctx.stroke(path,with:.color(.black.opacity(0.6)),lineWidth:1.9)
                ctx.rotate(by:.degrees(90))
            }
            let blue=StudioPalette.sky
            if transfer == .crossDiamond {
                for _ in 0..<2 {
                    var slip=Path()
                    slip.move(to:CGPoint(x:-5,y:-49))
                    slip.addCurve(to:CGPoint(x:-27,y:0),control1:CGPoint(x:-6,y:-28),control2:CGPoint(x:-27,y:-22))
                    slip.addCurve(to:CGPoint(x:-5,y:49),control1:CGPoint(x:-27,y:22),control2:CGPoint(x:-6,y:28))
                    deck(slip,blue,4.1)
                    let dot=Path(ellipseIn:CGRect(x:-31,y:-4,width:8,height:8))
                    ctx.fill(dot,with:.color(StudioPalette.amber))
                    ctx.rotate(by:.degrees(180))
                }
            }else if transfer != .crossStraight {
                for _ in 0..<4 {
                    var branch=Path()
                    let extent:CGFloat=transfer == .crossLeaf ? 46:38
                    branch.move(to:CGPoint(x:-extent-8,y:-3))
                    branch.addCurve(to:CGPoint(x:-3,y:-extent-8),control1:CGPoint(x:-extent*0.32,y:-5),control2:CGPoint(x:-5,y:-extent*0.32))
                    deck(branch,blue,3.45)
                    ctx.rotate(by:.degrees(90))
                }
            }
            if transfer == .crossLeaf {
                for _ in 0..<4 {
                    var leaf=Path()
                    leaf.move(to:CGPoint(x:-2,y:-4))
                    leaf.addCurve(to:CGPoint(x:6,y:-22),control1:CGPoint(x:24,y:-4),control2:CGPoint(x:26,y:-23))
                    leaf.addCurve(to:CGPoint(x:-4,y:4),control1:CGPoint(x:-5,y:-21),control2:CGPoint(x:-3,y:-8))
                    deck(leaf,StudioPalette.amber,2.9)
                    ctx.rotate(by:.degrees(90))
                }
            }
            if transfer == .crossTurbine {
                for _ in 0..<4 {
                    var arm=Path()
                    arm.move(to:CGPoint(x:-46,y:4))
                    arm.addCurve(to:CGPoint(x:11,y:11),control1:CGPoint(x:-24,y:4),control2:CGPoint(x:1,y:23))
                    arm.addCurve(to:CGPoint(x:4,y:-46),control1:CGPoint(x:23,y:1),control2:CGPoint(x:4,y:-24))
                    deck(arm,StudioPalette.amber,3.1)
                    ctx.rotate(by:.degrees(90))
                }
            }
            if transfer == .crossFly {
                for i in 0..<4 {
                    var arm=Path()
                    arm.move(to:CGPoint(x:-46,y:-4))
                    arm.addCurve(to:CGPoint(x:4,y:46),control1:CGPoint(x:-16,y:-3),control2:CGPoint(x:2,y:9))
                    deck(arm,i<2 ? StudioPalette.amber:accent,3.4)
                    ctx.rotate(by:.degrees(i==1 ? 90:180))
                }
            }
            if transfer == .crossSurvey {
                ctx.rotate(by:.degrees(17))
                let dot=Path(ellipseIn:CGRect(x:-15,y:-15,width:30,height:30))
                ctx.fill(dot,with:.color(.black.opacity(0.88)))
                ctx.stroke(dot,with:.color(accent),lineWidth:2)
                ctx.draw(Image(systemName:"sparkles"),in:CGRect(x:-9,y:-9,width:18,height:18))
            }
        }.accessibilityHidden(true)
    }
}

extension Studio {
    func transferCard(_ type:CrossDesign)->GameOption {
        let preset=switch type {
        case .crossStraight:0
        case .crossOuter,.crossDiamond:4
        case .crossSurvey,.crossLeaf,.crossFly,.crossTurbine:8
        }
        return GameOption(text(type.rawValue),"arrow.triangle.branch",text(type.rawValue+"Hint"),
                          hue:type == .crossFly ? StudioPalette.amber:accent,
                          badge:type == .crossStraight ? "":text("crossUpTo")+" \(preset)",transfer:type)
    }
}
struct TransferChooser:View {
    @ObservedObject var s:Studio
    @Binding var design:CrossDesign
    var field:ChoiceField<CrossDesign> {
        ChoiceField(s,s.text("crossStyle"),hint:s.text("crossHelp"),selection:$design,
                    choices:CrossDesign.allCases,card:s.transferCard)
    }
    var body:some View {field}
}
