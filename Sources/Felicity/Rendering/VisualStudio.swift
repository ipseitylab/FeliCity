import AppKit
import Metal
import SwiftUI
import FelicityContracts
import simd

/// .cube tables use red-fastest order. Store the parsed half-float texels,
/// independent of external paths, within the existing 1 MiB camera chunk.
struct DisplayCube:Equatable,Codable,Sendable {
    var title:String
    var side:Int
    var minimum:V3
    var maximum:V3
    var texels:Data
    var valid:Bool {
        guard (2...33).contains(side),title.utf8.count<=256,texels.count==side*side*side*8,
              (0..<3).allSatisfy({minimum[$0] >= -64 && maximum[$0]<=64 && maximum[$0]-minimum[$0]>0.00001})
        else{return false}
        return texels.withUnsafeBytes{b in
            for i in stride(from:0,to:b.count,by:2){
                let v=b.loadUnaligned(fromByteOffset:i,as:Float16.self)
                if !v.isFinite || abs(v)>64 {return false}
            }
            return true
        }
    }
    init(_ url:URL)throws{
        let error=Violation("invalidCube")
        let bytes=try AssetAdapter.read(url,limit:4<<20)
        guard let source=String(data:bytes,encoding:.utf8) else{throw error}
        var n=0,lo=V3.zero,hi=V3(repeating:1),data=Data(),headers=Set<String>()
        source.enumerateLines{line,stop in
            let words=line.prefix(while:{$0 != "#"}).split(whereSeparator:{$0.isWhitespace})
            guard let first=words.first else{return}
            let field=String(first)
            func triple(_ tokens:ArraySlice<Substring>)->V3? {
                guard tokens.count==3 else{return nil}
                let values=tokens.compactMap{Float($0)}
                guard values.count==3,values.allSatisfy({$0.isFinite && abs($0)<=64}) else{return nil}
                return V3(values[0],values[1],values[2])
            }
            func reject(){n=0;stop=true}
            switch field {
            case "TITLE","LUT_3D_SIZE","DOMAIN_MIN","DOMAIN_MAX":
                guard data.isEmpty,headers.insert(field).inserted else{return reject()}
                if field=="LUT_3D_SIZE" {
                    guard words.count==2,let dim=Int(words[1]),(2...33).contains(dim) else{return reject()}
                    n=dim;data.reserveCapacity(n*n*n*8)
                }else if field != "TITLE" {
                    guard let vector=triple(words.dropFirst()) else{return reject()}
                    if field=="DOMAIN_MIN" {lo=vector}else{hi=vector}
                }
            default:
                guard n>0,data.count<n*n*n*8,let v=triple(words[...]) else{return reject()}
                let pixel=SIMD4<Float16>(Float16(v.x),Float16(v.y),Float16(v.z),1)
                withUnsafeBytes(of:pixel){data.append(contentsOf:$0)}
            }
        }
        title=String(url.lastPathComponent.prefix(60))
        side=n;minimum=lo;maximum=hi;texels=data
        guard valid else{throw error}
    }
    static func texture(_ cube:Self?,_ device:MTLDevice)throws->MTLTexture {
        guard cube?.valid != false else{throw Violation("invalidCube")}
        let n=cube?.side ?? 1
        let spec=MTLTextureDescriptor()
        spec.textureType = .type3D;spec.width=n;spec.height=n;spec.depth=n
        spec.pixelFormat = .rgba16Float;spec.storageMode = .shared;spec.usage = .shaderRead
        guard let texture=device.makeTexture(descriptor:spec) else{throw Violation("capacity")}
        let data=cube?.texels ?? Data(count:8)
        data.withUnsafeBytes{b in
            texture.replace(region:MTLRegionMake3D(0,0,0,n,n,n),mipmapLevel:0,slice:0,
                            withBytes:b.baseAddress!,bytesPerRow:n*8,bytesPerImage:n*n*8)
        }
        return texture
    }
}
struct VisualSettings:Codable,Equatable,Sendable {
    var manualSun=false
    var azimuth:Float=225,elevation:Float=38
    var exposure:Float=0,bloom:Float=0,aperture:Float=0,tilt:Float=0,focus:Float=1
    var distanceScale:Float=1,haze:Float=1,air:Float=0,particles:Float=0
    var meadow:Float=1,stone:Float=1
    var occlusion:Float=0,reflections:Float=0
    var cube:DisplayCube?
    var intensity:Float=1
    var valid:Bool {
        (0...360).contains(azimuth) && (1...89).contains(elevation) && (-3...3).contains(exposure)
        && [bloom,aperture,tilt,air,particles,intensity,occlusion,reflections].allSatisfy{(0...1).contains($0)}
        && (0.1...3).contains(focus) && (0.5...2).contains(distanceScale) && (0...4).contains(haze)
        && (0.25...3).contains(meadow) && (0.25...3).contains(stone) && cube?.valid != false
    }
    var usesLens:Bool {occlusion>0 || reflections>0 || exposure != 0 || bloom>0 || aperture>0 || tilt>0 || (cube != nil && intensity>0)}
    var sun:V3 {
        let a=azimuth * .pi/180,e=elevation * .pi/180
        return V3(sin(a)*cos(e),sin(e),-cos(a)*cos(e))
    }
    func controls(_ camera:Camera)->LensControls {
        let lo=cube?.minimum ?? .zero,hi=cube?.maximum ?? V3(repeating:1)
        return .init(optics:V4(exp2(exposure),bloom,aperture,tilt),
            minimum:V4(lo,max(1,camera.range>0 ? camera.range:15)*focus),
            scale:V4(1/(hi-lo),cube==nil ? 0:intensity),
            projection:V4(2*tan(camera.fov * .pi/360),occlusion,reflections,0))
    }
}
struct LensControls {
    var optics,minimum,scale,projection:V4
}
extension Studio {
    func loadCube(){
        let panel=NSOpenPanel()
        panel.message=text("cubeHelp")
        guard panel.runModal() == .OK,let file=panel.url else{return}
        do{
            var v=viewRig.visual ?? VisualSettings()
            v.cube=try DisplayCube(file);viewRig.visual=v;dirty=true;version &+= 1
        }catch{toast("invalidCube")}
    }
}
extension HUD {
    private func visual<T>(_ key:WritableKeyPath<VisualSettings,T>)->Binding<T>{
        Binding(get:{(s.viewRig.visual ?? VisualSettings())[keyPath:key]},set:{new in
            var v=s.viewRig.visual ?? VisualSettings()
            v[keyPath:key]=new;s.viewRig.visual=v;s.dirty=true;s.version &+= 1
        })
    }
    @ViewBuilder var visualStudio:some View {
        let settings=s.viewRig.visual ?? VisualSettings()
        DisclosureGroup(t("visualStudio")){
            VStack(alignment:.leading,spacing:10){
                feature("directSun",visual(\.manualSun))
                if settings.manualSun {
                    slider("solarBearing",visual(\.azimuth),0...360,1,"°")
                    slider("solarHeight",visual(\.elevation),1...89,1,"°")
                    Text(t("visualOnly")).foregroundStyle(dim).font(.caption)
                }
                slider("exposureEV",visual(\.exposure),-3...3,0.1," EV")
                slider("glowBloom",visual(\.bloom),0...1,0.1,"")
                slider("studioGTAO",visual(\.occlusion),0...1,0.1,"")
                slider("studioSSR",visual(\.reflections),0...1,0.1,"")
                slider("focusAperture",visual(\.aperture),0...1,0.1,"")
                if settings.aperture>0 {slider("focusScale",visual(\.focus),0.1...3,0.1,"×")}
                slider("lensTilt",visual(\.tilt),0...1,0.1,"")
                slider("lightHaze",visual(\.haze),0...4,0.1,"×")
                slider("rayleigh",visual(\.air),0...1,0.1,"")
                slider("mie",visual(\.particles),0...1,0.1,"")
                slider("meadowMix",visual(\.meadow),0.25...3,0.05,"×")
                slider("rockMix",visual(\.stone),0.25...3,0.05,"×")
                slider("lodScale",visual(\.distanceScale),0.5...2,0.1,"×")
                if let table=settings.cube{
                    row("cubeName",table.title)
                    slider("cubeMix",visual(\.intensity),0...1,0.1,"")
                }
                HStack{
                    chip("loadCube",false){s.loadCube()}
                    if settings.cube != nil {chip("removeCube",false){visual(\.cube).wrappedValue=nil}}
                }
                chip("resetLighting",false){s.viewRig.visual=nil;s.dirty=true;s.version &+= 1}
            }.padding(.top,9)
        }
    }
}
