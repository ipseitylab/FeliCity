import SwiftUI
import AppKit

extension Section {
    /// A drop destination is a gap, 0...count. Remap policies using the
    /// original order of active travel strips, including moves past dividers.
    @discardableResult mutating func moveStrip(_ source:Int,before gap:Int)->Int? {
        guard var list=parts,list.indices.contains(source),(0...list.count).contains(gap) else{return nil}
        let target=gap>source ? gap-1:gap
        guard source != target else{return target}
        var active=0
        var order=list.map{strip->Int? in
            if !strip.kind.active {return nil}
            defer{active+=1}
            return active
        }
        let element=list.remove(at:source),key=order.remove(at:source)
        list.insert(element,at:target);order.insert(key,at:target)
        var trial=self
        trial.remap(order.compactMap{$0}.map(Optional.some))
        trial.parts=list
        guard trial.valid else{return nil}
        self=trial
        return target
    }
    @discardableResult mutating func dropStrip(_ description:String,before gap:Int)->Int? {
        let label=description.split(separator:"/")
        guard label.count==3,label[0]=="felicity-strip",let parts,(0...parts.count).contains(gap) else{return nil}
        if label[1]=="move",let start=Int(label[2]) {return moveStrip(start,before:gap)}
        guard label[1]=="add",let kind=StripKind(rawValue:String(label[2])),palette.contains(kind) else{return nil}
        var trial=self
        trial.append(kind,after:gap-1)
        guard trial.parts?.count==parts.count+1,trial.valid else{return nil}
        self=trial;return gap
    }
}

extension Strip {
    var swatchColor:Color {paint.map(swatch) ?? kind.color}
    mutating func choose(_ color:Color) {
        guard let rgb=NSColor(color).usingColorSpace(.sRGB) else{return}
        func channel(_ v:CGFloat)->Int {Int((max(0,min(1,v))*255).rounded())}
        paint=channel(rgb.redComponent)<<16 | channel(rgb.greenComponent)<<8 | channel(rgb.blueComponent)
    }
}

struct SurfacePaintPicker:View {
    @Binding var strip:Strip
    var label:String
    var reset:String
    static let choices=[0x414a50,0x80514a,0x9f4337,0x16786d,0x327392,0x617057,0xad9251]
    var body:some View {
        HStack(spacing:6) {
            ColorPicker(label,selection:Binding(get:{strip.swatchColor},set:{strip.choose($0)}),supportsOpacity:false)
                .labelsHidden().help(label)
            ForEach(Self.choices,id:\.self) {color in
                Button{strip.paint=color}label:{
                    Circle().fill(swatch(color)).frame(width:21,height:21)
                        .overlay(Circle().stroke(.white.opacity(strip.paint==color ? 1:0.24),lineWidth:strip.paint==color ? 2:1))
                }.buttonStyle(.plain).help(String(format:"#%06X",color))
                    .accessibilityLabel(label+String(format:" #%06X",color))
            }
            Spacer(minLength:0)
            Button(reset){strip.paint=nil}.font(.system(size:11)).buttonStyle(.plain).disabled(strip.paint==nil)
        }
    }
}
