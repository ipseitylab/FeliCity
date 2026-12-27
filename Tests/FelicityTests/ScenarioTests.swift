import Testing
import Foundation
@testable import Felicity

struct ScenarioTests {
    @Test func thresholdsAndLossAreSticky()throws {
        var c=try City.start(sample:false)
        var rules=ScenarioRules()
        rules.consecutive=2;rules.retention=90;rules.happiness=60;rules.surplus=true
        c.town.population=1100;c.town.happiness=0.7
        try c.beginChallenge(rules,goal:1000,days:12)
        c.decor.evaluate(c.town)
        #expect(c.decor.outcome==0 && c.decor.challenge?.elapsed==1)
        c.town.hour+=1;c.town.expenses=1
        c.decor.evaluate(c.town)
        #expect(c.decor.challenge?.elapsed==0)
        c.town.revenue=1
        for _ in 0..<2 {c.town.hour+=1;c.decor.evaluate(c.town)}
        #expect(c.decor.outcome==1)
        c.town.population=700
        c.decor.evaluate(c.town)
        #expect(c.decor.outcome==1)
        c.town.population=1200
        try c.beginChallenge(rules,goal:1000,days:15)
        c.town.population=1020;c.decor.evaluate(c.town)
        #expect(c.decor.outcome == -1 && c.decor.challenge?.failedTarget=="scenarioLostPeople")
    }
    @Test func scheduledDisasterSurvivesRestart()throws{
        var c=try City.start(sample:false)
        var rules=ScenarioRules()
        rules.hazard = .meteor;rules.delay=3
        try c.beginChallenge(rules,goal:1000,days:25)
        let p=c.rig.camera.focus.plane,old=c.land.h(p)
        c.town.hour+=2
        let early=c.scriptHazard();#expect(!early)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        var saved=try WorldFile.read(url)
        saved.town.hour+=1
        let triggered=saved.scriptHazard();#expect(triggered)
        #expect(saved.land.h(p)<old && saved.town.market.alert?.event == .meteor)
        saved.town.market.alert=nil
        let again=saved.scriptHazard();#expect(!again)
        saved.town.hour=saved.decor.deadline*24
        saved.decor.evaluate(saved.town)
        #expect(saved.decor.outcome == -1)
    }
}
