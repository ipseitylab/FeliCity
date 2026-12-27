import Testing
import Foundation
import simd
@testable import Felicity

@Suite struct BlueprintProgramTests {
    private func fixture() throws -> Data {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try Data(contentsOf:root.appendingPathComponent("Fixtures/Courtyard.json"))
    }

    @Test func directoryAndLocalizedPlacement() throws {
        let bytes = try fixture()
        let program = try JSONDecoder().decode(BlueprintProgram.self,from:bytes)
        #expect(try program.orderedModules().map(\.id) == ["harbor.corner","harbor.square"])
        let blueprint = try Drawing.load(bytes)
        #expect(blueprint.displayName("zh-Hans-CN") == "四灯庭院")
        #expect(blueprint.displayName("fr") == "Courtyard with four lanterns")
        let objects = blueprint.run(at:V2(25,50),angle:0)
        #expect(objects.count == 8)
        #expect(objects.filter{$0.kind == .lamp}.count == 4)
        #expect(distance(objects[0].point,V2(13,38)) < 0.001)
        #expect(distance(objects[1].point,V2(25,41)) < 0.001)
        #expect(distance(objects[6].point,V2(13,62)) < 0.001)
        var reordered = program
        reordered.modules.reverse()
        #expect(try reordered.evaluate().run(at:V2(25,50),angle:0) == objects)
    }
    @Test func refusesCyclesMissingDependenciesAndDuplicateOwnership() throws {
        let original = try JSONDecoder().decode(BlueprintProgram.self,from:fixture())
        var bad = original
        bad.modules[1].requires = ["harbor.square"]
        #expect(throws:(any Error).self) { try bad.evaluate() }
        bad = original
        bad.modules[0].requires = ["external.object"]
        #expect(throws:(any Error).self) { try bad.evaluate() }
        bad = original
        bad.modules.append(bad.modules[1])
        #expect(throws:(any Error).self) { try bad.evaluate() }
        bad = original
        bad.modules[0].requires = []
        #expect(throws:(any Error).self) { try bad.evaluate() }
    }
    @Test func sandboxLimits() throws {
        func reject(_ instructions:String) {
            let json = """
            {"version":3,"id":"test.unit","entry":"test.unit","modules":[
                {"id":"test.unit","requires":[],"instructions":[\(instructions)]}
            ]}
            """
            #expect(throws:(any Error).self) {try Drawing.load(Data(json.utf8))}
        }
        reject(#"{"op":"native"}"#)
        reject(#"{"op":"place","kind":"customModel","size":2}"#)
        reject(#"{"op":"move","x":513},{"op":"place","kind":"lamp","size":2}"#)
        reject(#"{"op":"pop"}"#)
        reject(#"{"op":"push","count":33}"#)
        reject(#"{"op":"place","kind":"tree","size":1,"count":128},{"op":"place","kind":"lamp","size":1}"#)
        let work = String(repeating:#"{"op":"turn","degrees":1,"count":128},"#,count:32)
        reject(work + #"{"op":"place","kind":"tree","size":3}"#)
    }
}
