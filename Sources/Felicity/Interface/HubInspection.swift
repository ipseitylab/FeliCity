import AppKit
import simd
import FelicityContracts

extension InterfaceCheck {
    static func checkHubs(_ desktop:Desktop,_ size:CGSize,_ names:Set<String>,
                          _ snapshot:@MainActor (String) async throws ->Void)async throws {
        let s=desktop.studio
        s.dimensions=V2(Float(size.width),Float(size.height))
        if names.contains(where:{$0.hasPrefix("hub-diamond")}) {
            let base=try TransferInspection.diamondSite()
            try s.changeCity(base);s.paused=true;s.sun=3.83;s.changeTool(.road)
            s.changeMode(.adaptiveHub)
            s.viewRig.camera=Camera(focus:[0,15,0],yaw:0,pitch:1.34,range:1350)
            s.pointer(s.dimensions/2,size:s.dimensions);s.click()
            guard s.hub?.site.legs.count==4 else{throw Violation("diamond site")}
            s.editHub{$0.radius=440;$0.design = .crossDiamond}
            s.frameHub()
            try await s.waitForEdits()
            try await snapshot("hub-diamond")
            guard let result=s.draft.preview,s.hubReady,let job=s.hub,
                  result.candidate.roads.filter(job.shows).count==4,
                  result.hubAccess?.open==12,result.net.unsupported.isEmpty else{
                throw Violation(s.draft.problem ?? "diamond preview")
            }
            s.confirmHub();try await s.waitForEdits()
            guard result.candidate==s.city.plan,s.canUndo else{throw Violation("diamond commit")}
            let nodes=s.built.net.junctions.filter(\.surfaceTerminal)
            guard nodes.count==2,nodes.allSatisfy({$0.paved && $0.streetProgram != nil}) else{throw Violation("diamond lights")}
            print("Diamond • 4 ramps • 2 signalized terminals • 12/12 directions")
            s.changeTool(.camera);s.panel=false
            s.viewRig.camera=Camera(focus:[0,20,0],yaw:0.24,pitch:1.05,range:967)
            try await snapshot("hub-diamond-built")
            s.viewRig.camera=Camera(focus:nodes[0].center,yaw:-0.81,pitch:0.37,range:108)
            try await snapshot("hub-diamond-foot")
            s.move(true);try await s.waitForEdits()
            guard s.city.plan==base.plan else{throw Violation("diamond undo")}
            s.move(false);try await s.waitForEdits()
            guard s.city.plan==result.candidate else{throw Violation("diamond redo")}
            s.changeTool(.road);s.changeMode(.adaptiveHub);s.hubClick(.zero);s.frameHub()
            try await s.waitForEdits()
            guard s.hub?.site.fixed==true,s.hubReady,s.hub?.design == .crossDiamond,
                  s.draft.preview?.hubAccess?.open==12 else{throw Violation(s.draft.problem ?? "diamond revisit")}
            s.back()
            if names.contains("hub-diamond-section") {
                s.changeMode(.replace);s.roadLevel = .raisedRoad;s.keepProfile=true
                s.editExtent = .hubSection
                var wide=Section.preset(.avenue)
                wide.lanes=6;s.section=wide
                s.viewRig.camera=Camera(focus:[-93,17,0],yaw:0.19,pitch:1.15,range:1230)
                let lens=Projection(camera:s.viewRig.camera,size:s.dimensions)
                guard let at=result.net.crossings.first?.center,let screen=lens.point(at) else{throw Violation("projection")}
                s.pointer(screen,size:s.dimensions,bypass:true)
                try await s.waitForEdits()
                try await snapshot("hub-diamond-section")
                guard let changed=s.draft.preview,s.draft.problem==nil,
                      changed.candidate.roads.contains(where:{$0.section.lanes==6}),
                      changed.candidate.roads.filter({$0.connector?.diamond==true}).count==4 else{
                    throw Violation(s.draft.problem ?? "diamond upgrade")
                }
                s.click();try await s.waitForEdits()
                guard changed.candidate==s.city.plan else{throw Violation("diamond upgrade commit")}
                s.move(true);try await s.waitForEdits()
                guard s.city.plan==result.candidate else{throw Violation("diamond upgrade undo")}
            }
        }
        if names.contains("hub-single") {
            var base=try TransferInspection.diamondSite()
            base.plan.roads.removeLast()
            try s.changeCity(base);s.paused=true;s.sun=3.83;s.changeTool(.road);s.changeMode(.adaptiveHub)
            s.hubClick(.zero)
            s.editHub{$0.radius=440;$0.design = .crossDiamond};s.frameHub()
            try await s.waitForEdits()
            try await snapshot("hub-single")
            guard let result=s.draft.preview,s.hubReady,
                  result.net.junctions.filter({$0.surfaceTerminal && $0.paved}).count==1,
                  result.hubAccess?.open==6 else{throw Violation(s.draft.problem ?? "single point")}
            s.confirmHub();try await s.waitForEdits()
            guard result.candidate==s.city.plan else{throw Violation("single commit")}
        }
        if !names.intersection(["hub-arm","hub-preview","hub-built","hub-viaduct","hub-profile"]).isEmpty {
            var base=try TransferInspection.sample(.crossStraight)
            base.plan=Plan()
            for angle:Float in [-0.13,0.77,1.43] {
                let v=V2(cos(angle),sin(angle))*805
                try base.plan.make(.straight,[-v,v],.preset(.avenue),base.land)
            }
            try s.changeCity(base);s.paused=true;s.sun=3.83;s.changeTool(.road)
            s.changeMode(.adaptiveHub)
            s.viewRig.camera=Camera(focus:[0,9,0],yaw:0,pitch:1.34,range:1910)
            s.dimensions=V2(Float(size.width),Float(size.height))
            s.pointer(s.dimensions/2,size:s.dimensions)
            try await snapshot("hub-arm")
            s.click()
            guard let hub=s.hub,hub.site.legs.count==6 else{throw Violation("hub selection")}
            s.frameHub()
            s.editHub{$0.design = .crossTurbine}
            try await s.waitForEdits()
            try await snapshot("hub-preview")
            guard let result=s.draft.preview,s.hubReady,let job=s.hub else{throw Violation(s.draft.problem ?? "hub preview")}
            let branchCount=result.candidate.roads.filter(job.shows).count
            guard let access=result.hubAccess,access.open==30,access.possible==30,
                  access.streetCount==2,branchCount==8 else{throw Violation("hub access \(result.hubAccess?.unavailable ?? [])")}
            print("Hub preview",branchCount,"ramps",access.open,"directions",result.net.unsupported.count,"unsupported",result.survey.clearance,"clearance")
            s.confirmHub();try await s.waitForEdits()
            guard result.candidate==s.city.plan,s.canUndo else{throw Violation("hub commit")}
            s.changeTool(.camera);s.panel=false
            s.viewRig.camera=Camera(focus:[0,15,0],yaw:-0.18,pitch:1.06,range:1380)
            try await snapshot("hub-built")
            s.viewRig.camera=Camera(focus:[0,15,0],yaw:0.67,pitch:0.24,range:338)
            try await snapshot("hub-profile")
            s.move(true);try await s.waitForEdits()
            guard s.city.plan==base.plan else{throw Violation("hub undo")}
            s.move(false);try await s.waitForEdits()
            guard s.city.plan==result.candidate else{throw Violation("hub redo")}
            s.changeTool(.road);s.changeMode(.adaptiveHub);s.hubClick(.zero);s.frameHub()
            try await s.waitForEdits()
            guard s.hub?.site.fixed==true,s.hubReady else{throw Violation(s.draft.problem ?? "hub revisit")}
            try await snapshot("hub-viaduct")
            s.back()
            guard s.hub==nil,s.city.plan==result.candidate else{throw Violation("hub cancel")}
        }
    }
}
