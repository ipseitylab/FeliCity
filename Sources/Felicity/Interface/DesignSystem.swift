import AppKit
import SwiftUI
import ImageIO

enum StudioPalette {
    static let amber=swatch(0xF8C873)
    static let aqua=swatch(0x6DDFD2)
    static let sky=swatch(0x88C5FF)
    static let meadow=swatch(0x9FDC8C)
    static let coral=swatch(0xFF907B)
    static let lavender=swatch(0xB9ACFF)
    static let paper=swatch(0xF0F6F8)
    static let background=swatch(0x0D1B27)
    static let deck=swatch(0x192937)
    static let edge=Color.white.opacity(0.115)
}

/// Keep a short panel at its content height. When space runs out, only
/// the body scrolls, leaving the controls above and below it in place.
struct PanelScroll<Content: View>: View {
    let tint: Color
    var floating = false
    @ViewBuilder var content: Content
    @State private var height: CGFloat?
    @State private var available: CGFloat?
    private var overflow: Bool { (height ?? 0) > (available ?? .infinity) }
    @State private var more = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled(floating && !overflow)
            .clipShape(.rect(cornerRadius: floating ? 15 : 0).inset(by: floating && !overflow ? -36 : 0))
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY > 2 }
                action: { _, value in more = value }
            if overflow {
                Image(systemName: "chevron.compact.down").font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint).frame(width: 30, height: 14)
                    .background(.black.opacity(floating ? 0.42 : 0), in: Capsule())
                    .opacity(more ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(maxHeight: height)
        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { available = $0 }
    }
}

/// Related readings sit closer together than separate sections or controls.
struct PanelRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Preserve a common trailing edge for amounts and units. Long names and
/// translated values can use separate lines without squeezing each other.
struct PanelValue: View {
    let title: String
    let value: String
    let tone: Color

    var body: some View {
        let label = Text(title).foregroundStyle(dim)
        let amount = Text(value).monospacedDigit().foregroundStyle(tone)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                label.fixedSize()
                Spacer(minLength: 10)
                amount.fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                label.multilineTextAlignment(.leading)
                amount.multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.system(size: 12)).lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
private struct HUDBackdrop {
    let image: CGImage
    let size: CGSize
}
private extension EnvironmentValues {
    @Entry var hudBackdrop: HUDBackdrop?
}

struct HUDGlassHost: ViewModifier {
    @ObservedObject var glass: HUDGlass
    let size: CGSize
    let playing: Bool
    @SwiftUI.Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let enabled = playing && !reduceTransparency
        content
            .coordinateSpace(name: "HUD map")
            .environment(\.hudBackdrop, enabled ? glass.image.map { HUDBackdrop(image: $0, size: size) } : nil)
            .onChange(of: enabled, initial: true) { _, active in glass.enabled = active }
            .onDisappear { glass.enabled = false }
    }
}

struct CockpitMaterial:ViewModifier {
    let radius:CGFloat
    var accentColor:Color=StudioPalette.sky
    @SwiftUI.Environment(\.hudBackdrop) private var backdrop
    func body(content:Content)->some View {
        let mask=RoundedRectangle(cornerRadius:radius,style:.continuous)
        content.background {
            Group {
                if let backdrop {
                    GeometryReader { proxy in
                        let frame=proxy.frame(in:.named("HUD map"))
                        Image(decorative:backdrop.image,scale:1)
                            .resizable().interpolation(.high)
                            .frame(width:backdrop.size.width,height:backdrop.size.height)
                            .position(x:backdrop.size.width/2-frame.minX,y:backdrop.size.height/2-frame.minY)
                    }
                    .clipShape(mask)
                    .allowsHitTesting(false)
                } else {
                    mask.fill(swatch(0x242831))
                }
            }
            .overlay {
                mask.fill(LinearGradient(colors:[swatch(0x333845).opacity(0.30),swatch(0x080E1A).opacity(0.32)],
                                         startPoint:.topLeading,endPoint:.bottomTrailing))
            }
            .overlay{mask.strokeBorder(LinearGradient(colors:[.white.opacity(0.38),accentColor.opacity(0.10)],
                     startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.85)}
            .shadow(color:.black.opacity(0.22),radius:13,y:6)
            .shadow(color:.black.opacity(0.146),radius:2,y:1)
        }
    }
}
extension View {
    func cockpit(_ radius:CGFloat=17,color:Color=StudioPalette.sky)->some View {
        modifier(CockpitMaterial(radius:radius,accentColor:color))
    }
    func recess(_ radius:CGFloat=11,selected:Bool=false,color:Color=accent)->some View {
        let cut=RoundedRectangle(cornerRadius:radius,style:.continuous)
        return background(selected ? color.opacity(0.135):Color.black.opacity(0.129),in:cut)
            .overlay{cut.strokeBorder(selected ? color.opacity(0.829):.white.opacity(0.081),lineWidth:selected ? 1.43:0.72)}
    }
    func instrument(_ size:CGFloat=13,weight:Font.Weight = .semibold)->some View {
        font(.system(size:size,weight:weight,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.79)
    }
}
struct TouchPoint:ButtonStyle {
    var on=false
    var hue=accent
    var radius:CGFloat=9
    var quiet=false
    func makeBody(configuration:Configuration)->some View {
        HoverPoint(label:configuration.label,on:on,held:configuration.isPressed,hue:hue,radius:radius,quiet:quiet)
    }
    private struct HoverPoint:View {
        let label:ButtonStyle.Configuration.Label
        let on,held:Bool
        let hue:Color
        let radius:CGFloat
        let quiet:Bool
        @State private var hovered=false
        var body:some View {
            let fill:Color=on ? hue:hovered ? .white.opacity(0.154):.white.opacity(quiet ? 0.001:0.067)
            label.foregroundStyle(on ? ink:Color.white.opacity(hovered ? 1:0.946))
                .background(fill,in:RoundedRectangle(cornerRadius:radius,style:.continuous))
                .contentShape(RoundedRectangle(cornerRadius:radius))
                .scaleEffect(held ? 0.968:1)
                .animation(.easeOut(duration:0.092),value:held)
                .onHover{hovered=$0}
        }
    }
}
struct BadgeButton:View {
    var symbol:String
    var title:String
    var active=false
    var tint=accent
    var extent:CGFloat=31
    var action:()->Void
    var body:some View {
        Button(action:action) {
            Image(systemName:symbol).symbolRenderingMode(.hierarchical).font(.system(size:14,weight:.semibold))
                .frame(width:extent,height:extent)
        }.buttonStyle(TouchPoint(on:active,hue:tint)).help(title).accessibilityLabel(title)
    }
}
struct GaugeLabel:View {
    var title,value:String
    var icon:String
    var color:Color=accent
    var body:some View {
        HStack(spacing:7){
            Image(systemName:icon).font(.system(size:14,weight:.semibold)).foregroundStyle(color).frame(width:20)
            VStack(alignment:.leading,spacing:2){
                Text(title).font(.system(size:10.5,weight:.medium)).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.74)
                Text(value).instrument(13)
            }
        }
    }
}
@MainActor
enum ArtCache {
    static let pictures:NSCache<NSString,NSImage>={
        let cache=NSCache<NSString,NSImage>()
        cache.totalCostLimit=38<<20
        cache.countLimit=170
        return cache
    }()
    static func url(_ id:String)->URL? {
        Bundle.module.url(forResource:CataloguePortrait.key(id),withExtension:"png",subdirectory:"Resources/Catalogue")
    }
    static func load(_ id:String,compact:Bool=false)->NSImage? {
        let path=CataloguePortrait.key(id)
        let key=(compact ? "small/"+path:path) as NSString
        if let image=pictures.object(forKey:key){return image}
        guard let location=url(id),let input=CGImageSourceCreateWithURL(location as CFURL,nil) else{return nil}
        let options=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                     kCGImageSourceThumbnailMaxPixelSize:compact ? 128:384,
                     kCGImageSourceShouldCacheImmediately:true] as CFDictionary
        guard let pixels=CGImageSourceCreateThumbnailAtIndex(input,0,options) else{return nil}
        let art=NSImage(cgImage:pixels,size:NSSize(width:pixels.width,height:pixels.height))
        art.isTemplate=false
        pictures.setObject(art,forKey:key,cost:pixels.bytesPerRow*pixels.height)
        return art
    }
}
struct ModelArt:View,Equatable {
    let id:String
    var small=false
    var fallback="building.2.fill"
    init(_ id:String,small:Bool=false,symbol:String="building.2.fill"){
        self.id=id;self.small=small;self.fallback=symbol
    }
    init(_ car:VehicleModel,_ paint:FleetPaint?=nil,small:Bool=false) {
        self.init(StudioLight.portraitKey(car,paint ?? car.portraitPaint),small:small,symbol:"car.fill")
    }
    var body:some View {
        if let picture=ArtCache.load(id,compact:small) {
            Image(nsImage:picture).resizable().interpolation(.high).aspectRatio(contentMode:.fit)
                .shadow(color:.black.opacity(0.267),radius:small ? 1.7:3.3,y:small ? 1.4:3.1)
                .accessibilityHidden(true)
        }else{
            Image(systemName:fallback).resizable().aspectRatio(contentMode:.fit)
                .padding(6).foregroundStyle(accent).accessibilityHidden(true)
        }
    }
}
struct LightTable:View {
    let tint:Color
    var selected:Bool=false
    var body:some View {
        ZStack {
            LinearGradient(colors:[swatch(0x4B6274),swatch(0x273C4D)],startPoint:.topLeading,endPoint:.bottomTrailing)
            LinearGradient(colors:[tint.opacity(selected ? 0.29:0.133),Color.clear],startPoint:.topTrailing,endPoint:.bottomLeading)
            Canvas{ctx,size in
                let w=size.width,h=size.height
                var lines=Path()
                for sign:CGFloat in [-1,1] {
                    for j in -5...5 {
                        let x=w*(0.5+CGFloat(j)*0.203)
                        lines.move(to:CGPoint(x:x,y:h*0.426))
                        lines.addLine(to:CGPoint(x:x+sign*h*1.1,y:h))
                    }
                }
                ctx.stroke(lines,with:.color(.white.opacity(0.095)),lineWidth:0.64)
            }.mask(LinearGradient(colors:[.clear,.clear,.white],startPoint:.top,endPoint:.bottom))
            Ellipse().fill(Color.black.opacity(0.257)).frame(maxWidth:.infinity).scaleEffect(x:0.69,y:0.13)
                .offset(y:9).blur(radius:6)
        }.allowsHitTesting(false)
    }
}
/// Keep AppKit's continuous slider tracking and keyboard controls. Quantise
/// in model space to avoid drawing hundreds of ticks over a compact track.
struct StepSlider:View {
    var value:Binding<Float>
    var bounds:ClosedRange<Float>
    var step:Float
    var tint=accent
    var origin:Float?
    private var stepped:Binding<Float>{
        Binding(get:{clamp(value.wrappedValue,bounds.lowerBound,bounds.upperBound)},set:{f in
            let a=origin ?? bounds.lowerBound
            let next=clamp(a+((f-a)/step).rounded()*step,bounds.lowerBound,bounds.upperBound)
            if abs(value.wrappedValue-next)>0.00001 {value.wrappedValue=next}
        })
    }
    var body:some View{
        Slider(value:stepped,in:bounds).controlSize(.small).tint(tint)
            .accessibilityAdjustableAction{direction in
                let amount=direction == .increment ? step:-step
                stepped.wrappedValue+=amount
            }
    }
}
