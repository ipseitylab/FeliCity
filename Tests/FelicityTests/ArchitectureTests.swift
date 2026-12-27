import Foundation
import Testing
import simd
@testable import Felicity

struct ArchitectureTests {
    @Test func exposedSoffitClosesTheBottomWithoutDoublingTheRoof() {
        var form = Exterior(componentSize: [12, 8])
        form.block(0, 0, 18, 8, 6, 2, Finish.steel, top: Finish.pale, soffit: true)
        let mesh = form.vertices
        #expect(mesh.count == 36)
        var planes = [Float: Float]()
        for i in stride(from: 0, to: mesh.count, by: 3) {
            let a = mesh[i].xyz3, b = mesh[i + 1].xyz3, c = mesh[i + 2].xyz3
            if a.y == b.y && b.y == c.y {
                planes[a.y, default: 0] += cross(c - a, b - a).y / 2
            }
        }
        #expect(planes == [16: -48, 18: 48])
    }

    @Test func glyphsCoverExistingTransportAndNewShops() {
        let original=Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ -等候+消防救援应急医疗警察港务空运货物流城际快线进区".utf16)
        #expect(StencilAtlas.letters.starts(with:original))
        #expect(StencilAtlas.letters.count<=StencilAtlas.cells*StencilAtlas.cells)
        #expect(StencilAtlas.size/StencilAtlas.cells==64)
        let names="书店 花店 面包坊 中央百货 城际大厦 生鲜超市 日生咖啡 便利店 客栈"
        var form=Exterior(componentSize:[24,22])
        form.lettering(names,at:[0,2,1.75],axis:[1,0],height:0.42,paint:nil)
        let words=names.utf16.filter{$0 != 32}
        let decoded=stride(from:0,to:form.envelope.count,by:6).compactMap{i->UInt16? in
            let index=(-Int(form.envelope[i].w)-512)/4
            guard StencilAtlas.letters.indices.contains(index) else{return nil}
            return StencilAtlas.letters[index]
        }
        #expect(decoded==words)
    }
    @Test func historicalMuralsHaveFourUncaptionedFaces() {
        for scene in 0..<4 {
            var mesh = Exterior(componentSize: [12,6])
            mesh.victoryRelief(scene,[0,3,0])
            let corners=mesh.vertices.filter{$0.w <= -512}.map{-Int($0.w)-512}
            #expect(corners.count == 6)
            #expect(corners.allSatisfy { $0 >> 16 == 3 && (($0 >> 2) & 1023) == scene })
            #expect(Set(corners.map{$0 & 3}) == Set([0,1,2,3]))
            #expect(!mesh.hasFacadeName)
        }
    }

    @Test func unlabelledStylesHaveSharedStreetPlaques() throws {
        for asset in BuildingAsset.catalogue {
            let title=EntranceNames.catalogue[asset.label]
            if asset.leisureSite == .commonwealthSquare {
                #expect(title == nil)
                continue
            }
            let words=try #require(title)
            #expect(!words.local.isEmpty && !words.english.isEmpty)
            #expect((words.local+words.english).utf16.allSatisfy{StencilAtlas.index[$0] != nil})
            if asset.use != .offshoreBuoy {
                #expect(Exterior(BuildingForm(asset)).hasFacadeName, "\(asset.id) has no street lettering")
            }
        }
    }

    @Test func enamelAndBilingualSignsStayInTheGlyphRange() {
        for text in ["无主位","反法西斯纪念馆","中国远征军","TICKETS  02","LIVE","GATE 03","书店","PEARL DOME"] {
            let zh = FacadeNames.chinese(text)
            let en = FacadeNames.english(text)
            #expect(zh != en && en.utf8.allSatisfy { $0 < 128 })
            var mesh = Exterior(componentSize:[20, 3])
            mesh.notice(text, at:[0,2,1], height:0.8,paint:.chestnut,width:8)
            var glyphs=[Int:[UInt16]]()
            for i in stride(from:0,to:mesh.count,by:6) {
                let bits = Int(-mesh.envelope[i].w)-512
                #expect((bits>>12) & 15 == SignPaint.chestnut.rawValue)
                glyphs[bits>>16,default:[]].append(StencilAtlas.letters[(bits>>2) & 1023])
            }
            #expect(glyphs[SignLayout.bilingual.rawValue] == (zh+en).utf16.filter { $0 != 32 })
            #expect(glyphs[SignLayout.english.rawValue] == en.utf16.filter { $0 != 32 })
            #expect(mesh.envelope.allSatisfy { abs($0.x) <= 4.001 && abs($0.y-2) <= 0.401 })
        }
    }
    @Test(arguments:[Use.apartment,.mixed,.affordable,.tower,.eco,.office,.hotel,.retail,.leisure,.department,.organic])
    func windowBaysAndFasciasFitAllScales(_ use:Use) {
        for e in BuildingEdition.allCases {
            let form=BuildingForm(BuildingAsset(use,e))
            let geometry=Exterior(form)
            var degenerate=0,outside=0
            for tier in [geometry.envelope,geometry.features,geometry.trim] {
                #expect(tier.count.isMultiple(of:3))
                for i in stride(from:0,to:tier.count,by:3) {
                    let p=tier[i].xyz3,q=tier[i+1].xyz3,r=tier[i+2].xyz3
                    let area=length_squared(cross(q-p,r-p))
                    if !area.isFinite || area==0{degenerate+=1}
                    let extent=simd_max(abs(p.plane),simd_max(abs(q.plane),abs(r.plane)))
                    if simd_reduce_max(extent-geometry.half)>0.18{outside+=1}
                }
            }
            #expect(degenerate==0,"\(form.asset.id) zero area")
            #expect(outside==0,"\(form.asset.id) parcel setback")
            let finishes=Set(geometry.vertices.map{Int($0.w)})
            if use == .apartment || use == .mixed || use == .affordable {
                #expect(finishes.contains(Finish.living) && finishes.contains(Finish.louvers))
                #expect(!finishes.contains(Finish.jade))
                #expect(!geometry.vertices.contains{$0.y>1 && ($0.w==Float(Finish.canopy) || $0.w==Float(Finish.planted))})
            }
            if use == .retail || use == .mixed || use == .leisure || use == .organic {
                #expect(finishes.contains(Finish.display))
                #expect(geometry.trim.contains{$0.w < -512})
            }
        }
    }
}
