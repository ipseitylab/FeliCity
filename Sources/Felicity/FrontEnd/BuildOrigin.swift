import SwiftUI
import CivicCore
import Foundation

/// The game offers an identity for comparison. The independent verifier
/// lives outside the bundle, so it need not execute the app being checked.
struct BuildOrigin:Sendable,Equatable {
    enum Channel:String,Sendable,CaseIterable {
        case source,qa,local,community,developerID
    }
    let channel:Channel
    let team:String?
    static let repository = URL(string: "https://github.com/ipseitylab/FeliCity")!
    static let current:BuildOrigin = {
        #if FELICITY_DISTRIBUTION
        Self(channel:.developerID,team:String(cString:fel_player_team()))
        #elseif FELICITY_COMMUNITY
        Self(channel:.community,team:nil)
        #elseif FELICITY_PLAYER
        Self(channel:.local,team:nil)
        #else
        Self(channel:Bundle.main.bundleIdentifier=="city.felicity.mac.qa" ? .qa:.source,team:nil)
        #endif
    }()
    var branded:Bool {channel != .community}
    static let version:String = {
        if let value=Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String { return value }
        #if !FELICITY_PLAYER
        // SwiftPM copies the same release configuration used by app.sh.
        if let url=Bundle.module.url(forResource:"version",withExtension:"conf"),
           let config=try? String(contentsOf:url,encoding:.utf8),
           let line=config.split(separator:"\n").first(where:{$0.hasPrefix("version=")}) {
            return String(line.dropFirst("version=".count))
        }
        #endif
        return "dev"
    }()
    var name:String {branded ? "FeliCity":"Community City"}
    var bundleID:String {
        switch channel {
        case .community:"city.felicity.mac.community"
        case .source:"swiftpm"
        case .qa:"city.felicity.mac.qa"
        case .local,.developerID:"city.felicity.mac"
        }
    }
    var valid:Bool {
        if channel != .developerID {return team==nil}
        guard let team else{return false}
        return team.utf8.count==10 && team.utf8.allSatisfy{(65...90).contains($0) || (48...57).contains($0)}
    }
    var title:String {"origin"+channel.rawValue}
    // Retain the original player entry for language-pack compatibility.
    // It now describes the project instead of labelling the local build.
    static let projectDescription = "originLocal"
    static let communityLabel = "originGitHub"
    static let localizedIdentity:Set<String>=Set(Channel.allCases.map {"world.origin"+$0.rawValue.lowercased()})
        .union(["world.origincompare","world.originunsigned","world.origingithub"])

    static func projectText(_ description:String,linkLabel:String)->AttributedString {
        var text=AttributedString(description)
        if let range=text.range(of:linkLabel) {
            text[range].link=repository
            text[range].underlineStyle = .single
        }
        return text
    }

    var release:String {
        release(version:Self.version,build:Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
    }

    func release(version:String,build:String?)->String {
        name+"   "+version+(build.map{"  ("+$0+")"} ?? "")
    }
}

struct OriginPanel:View {
    @ObservedObject var s:Studio
    private let source=BuildOrigin.current

    private var project:some View {
        HStack(spacing:13) {
            CivicMark().frame(width:44,height:44)
            VStack(alignment:.leading,spacing:6) {
                Text(source.release).font(.system(size:16,weight:.semibold)).monospacedDigit()
                Text(BuildOrigin.projectText(s.text(BuildOrigin.projectDescription),
                                             linkLabel:s.text(BuildOrigin.communityLabel)))
                    .font(.body).foregroundStyle(dim).tint(accent)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    var body:some View {
        let signed=source.team != nil
        VStack(alignment:.leading,spacing:10) {
            if source.branded { project }
            if source.channel != .local {
                if source.branded { Divider() }
                HStack {
                    Label(s.text(source.title),systemImage:signed ? "checkmark.seal":"hammer")
                        .font(.headline).foregroundStyle(signed ? accent:.white)
                    Spacer()
                    if !source.branded { Text(source.release).font(.callout).foregroundStyle(.secondary) }
                    Text([source.bundleID,source.team.map{"Team ID  "+$0}].compactMap{$0}.joined(separator:"   ·   "))
                        .font(.system(.callout,design:.monospaced)).textSelection(.enabled)
                }
                if signed {
                    Text(s.text("originCompare")).font(.callout)
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }
        }.padding(15).background(.black.opacity(0.15),in:RoundedRectangle(cornerRadius:14))
    }
}
