import AppKit
import Foundation
import Testing
@testable import Felicity

struct BuildOriginTests {
    @Test func sourceVersionMatchesPackagedVersion() throws {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let config=try String(contentsOf:root.appending(path:"Scripts/version.conf"),encoding:.utf8)
        #expect(config.split(separator:"\n").contains("version=\(BuildOrigin.version)"))
    }

    @Test func releaseDisplaysTheCurrentVersionAndBuild() {
        let app = BuildOrigin(channel: .local, team: nil)
        #expect(app.release(version: "1.23", build: "49") == "FeliCity   1.23  (49)")
        #expect(app.release(version: "1.23", build: "50") == "FeliCity   1.23  (50)")
        #expect(app.release(version: "2.0", build: nil) == "FeliCity   2.0")
    }

    @Test @MainActor func markIsLegibleAtHUDSize() throws {
        let mark=try #require(CivicMark.artwork)
        let bitmap=try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:32,pixelsHigh:32,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
            bytesPerRow:0,bitsPerPixel:0))
        let context=try #require(NSGraphicsContext(bitmapImageRep:bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer{NSGraphicsContext.restoreGraphicsState()}
        NSGraphicsContext.current=context
        mark.draw(in:NSRect(x:0,y:0,width:32,height:32))
        var blueSky=0, sun=0
        var reflectedColumns=Set<Int>(), litRoadRows=Set<Int>()
        for y in 0..<32 {
            for x in 0..<32 {
                guard let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB),c.alphaComponent>0.9 else{continue}
                let (r,g,b)=(c.redComponent,c.greenComponent,c.blueComponent)
                if y<5, b>0.4, b>g, g>r, b-r>0.18 {blueSky+=1}
                // Sunset should also read on the glass, away from the disc and headlights.
                if (5...22).contains(x), (10...18).contains(y), r>0.64, r-b>0.18, r>g {
                    reflectedColumns.insert(x)
                }
                if r>0.8, g>0.6, r>g, g-b>0.07 {
                    if (25...28).contains(x), (13...17).contains(y), g>0.74 {sun+=1}
                    if y>=22 {litRoadRows.insert(y)}
                }
            }
        }
        #expect(blueSky>90)
        #expect(reflectedColumns.count>=5)
        #expect(sun>=3)
        #expect(litRoadRows.count>=7)
        for x in [0,31] {
            for y in [0,31] {#expect(bitmap.colorAt(x:x,y:y)?.alphaComponent==0)}
        }
    }

    @Test func identifyBuildAndIsolateCommunity() {
        let team = "B51Y5U321N"
        for kind in BuildOrigin.Channel.allCases {
            let local = BuildOrigin(channel: kind, team: nil)
            let signed = BuildOrigin(channel: kind, team: team)
            #expect(local.valid == (kind != .developerID))
            #expect(signed.valid == (kind == .developerID))
            #expect(local.branded == (kind != .community))
            #expect(localized(local))
        }
        let player = BuildOrigin(channel: .local, team: nil)
        let community = BuildOrigin(channel: .community, team: nil)
        #expect(player.name != community.name)
        #expect(player.bundleID != community.bundleID)
        for malformed in [team + "A", "", team.lowercased(), "X\n12345678", "A12345678", team + "\0", "A1234567é"] {
            #expect(!BuildOrigin(channel: .developerID, team: malformed).valid)
        }
    }

    private func localized(_ origin: BuildOrigin) -> Bool {
        BuildOrigin.localizedIdentity.contains("world." + origin.title.lowercased())
    }

    @Test func aboutLinksToTheProjectInBothLanguages() throws {
        #expect(BuildOrigin.repository.absoluteString == "https://github.com/ipseitylab/FeliCity")
        let words = try Words()
        let key = BuildOrigin.projectDescription
        #expect(BuildOrigin.localizedIdentity.contains("world." + key.lowercased()))
        for chinese in [true, false] {
            let note = words.text(key, chinese)
            #expect(note.contains("FeliCity") && note.contains("GitHub"))
            #expect(note.contains(chinese ? "开源" : "open-source"))
            #expect(!note.contains("\n"))
            let label = words.text(BuildOrigin.communityLabel, chinese)
            let text = BuildOrigin.projectText(note, linkLabel: label)
            #expect(String(text.characters) == note)
            #expect(!note.contains("https://"))
            let links = text.runs.filter { $0.link != nil }
            #expect(links.count == 1)
            let link = try #require(links.first)
            #expect(link.link == BuildOrigin.repository)
            #expect(String(text[link.range].characters) == (chinese ? "GitHub 社区" : "GitHub community"))
        }
        #expect(words.missing.isEmpty)
    }

    @Test func overlayTranslatesPlayWithoutReattributingBuild() throws {
        let base = try Words()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at: path)}
        var keys = BuildOrigin.localizedIdentity
        keys.formUnion(["world.name", "world.originalpipe"])
        let messages = keys.map { "\"\($0)\":{\"pattern\":\"override\",\"args\":{}}" }.joined(separator: ",")
        try Data("""
        {"version":1,"id":"community.overlay","locale":"en","namespace":"world","direction":"ltr",
        "messages":{\(messages)}}
        """.utf8).write(to:path)
        let translated = try base.replacingOverlay(at: path)
        for lang in [true, false] {
            for key in BuildOrigin.localizedIdentity {
                let short = String(key.dropFirst("world.".count))
                #expect(translated.text(short, lang) == base.text(short, lang))
            }
            #expect(translated.text("name",lang) == BuildOrigin.current.name)
            #expect(translated.text("originalPipe",lang) == "override")
        }
        #expect(translated.missing.isEmpty)
    }
}
