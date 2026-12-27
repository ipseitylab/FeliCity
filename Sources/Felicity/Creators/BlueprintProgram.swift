import Foundation
import FelicityContracts
import simd

/// The complete capabilities of a blueprint are moving a private cursor,
/// invoking declared modules and emitting ordinary placement proposals.
/// The interpreter never receives a City, URL, clock or random source.
struct BlueprintProgram: Codable, Sendable {
    struct Module: Codable, Sendable {
        let id: String
        var requires: [String]
        let instructions: [Instruction]
    }
    struct Instruction: Codable, Sendable {
        enum Opcode: String, Codable, Sendable { case move, turn, place, push, pop, call }
        let op: Opcode
        var x, z, height, degrees, size: Float?
        var kind: Detail?
        var module: String?
        var count, color: Int?
    }
    let version: Int
    let id: String
    let entry: String
    var modules: [Module]
    var languages: [LanguagePack]?

    static func identifier(_ name: String) -> Bool {
        name.utf8.count <= 75 && name.contains(".") && name != "world" && !name.hasPrefix("world.")
            && name.split(separator:".",omittingEmptySubsequences:false).allSatisfy { part in
                !part.isEmpty && part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }
            }
    }
    func orderedModules() throws -> [Module] {
        guard version == 3, Self.identifier(id), (1...32).contains(modules.count) else {throw Violation("badFile")}
        var unseen = [String:Module]()
        for module in modules {
            guard Self.identifier(module.id), unseen[module.id] == nil,
                  (1...256).contains(module.instructions.count),
                  Set(module.requires).count == module.requires.count else {throw Violation("badFile")}
            unseen[module.id] = module
        }
        guard unseen[entry] != nil else {throw Violation("badFile")}
        var result = [Module]()
        var loaded = Set<String>()
        while !unseen.isEmpty {
            let ready = unseen.values.filter {Set($0.requires).isSubset(of:loaded)}.sorted {$0.id < $1.id}
            guard !ready.isEmpty else {throw Violation("badFile")}
            for module in ready {
                result.append(module)
                loaded.insert(module.id)
                unseen.removeValue(forKey:module.id)
            }
        }
        return result
    }

    private func localizedNames() throws -> [String:String]? {
        guard let languages else {return nil}
        guard languages.count <= 32, let english = languages.first(where:{$0.locale == "en"}),
              english.namespace == id else {throw Violation("badFile")}
        var registry = LanguageRegistry()
        try registry.register(english:english)
        var names = [String:String]()
        for pack in languages {
            guard names[pack.locale] == nil else {throw Violation("badFile")}
            try registry.install(JSONEncoder().encode(pack),namespace:id)
            let title = try registry.format(id+".title")
            guard !title.isEmpty, title.utf8.count <= 256 else {throw Violation("badFile")}
            names[pack.locale] = title
        }
        return names
    }

    func evaluate() throws -> Drawing {
        struct Cursor { var point = V2.zero, height: Float = 0, yaw: Float = 0 }
        let order = try orderedModules()
        var loaded = [String:Module]()
        for module in order {
            for command in module.instructions where command.op == .call {
                guard let key = command.module, loaded[key] != nil, module.requires.contains(key) else {
                    throw Violation("badFile")
                }
            }
            loaded[module.id] = module
        }
        var cursor = Cursor()
        var stack = [Cursor]()
        var output = [Drawing.Operation]()
        var fuel = 4096
        func execute(_ name: String) throws {
            guard let module = loaded[name] else {throw Violation("badFile")}
            let base = stack.count
            for command in module.instructions {
                let count = command.count ?? 1
                guard (1...128).contains(count) else {throw Violation("capacity")}
                for _ in 0..<count {
                    fuel -= 1
                    guard fuel >= 0 else {throw Violation("capacity")}
                    switch command.op {
                    case .move:
                        let axis = V2(cos(cursor.yaw),sin(cursor.yaw))
                        cursor.point += axis*(command.x ?? 0) + perp(axis)*(command.z ?? 0)
                        cursor.height += command.height ?? 0
                        guard simd_reduce_max(abs(cursor.point)) <= 512, abs(cursor.height) <= 120 else {
                            throw Violation("badFile")
                        }
                    case .turn:
                        guard let degrees = command.degrees, abs(degrees) <= 360 else {throw Violation("badFile")}
                        cursor.yaw = (cursor.yaw+degrees*Float.pi/180).remainder(dividingBy:2*Float.pi)
                    case .push:
                        guard stack.count < 32 else {throw Violation("capacity")}
                        stack.append(cursor)
                    case .pop:
                        guard stack.count > base, let prior=stack.popLast() else {throw Violation("badFile")}
                        cursor = prior
                    case .place:
                        guard let kind = command.kind, kind != .customModel, let size = command.size,
                              output.count < 128 else {throw Violation("badFile")}
                        output.append(.init(kind:kind,x:cursor.point.x,z:cursor.point.y,size:size,
                                            height:cursor.height,yaw:cursor.yaw,color:command.color))
                    case .call:
                        guard let target=command.module else {throw Violation("badFile")}
                        try execute(target)
                    }
                }
            }
            guard stack.count == base else {throw Violation("badFile")}
        }
        try execute(entry)
        let flattened = Drawing(version:2,id:id,operations:output)
        var validated = try Drawing.load(JSONEncoder().encode(flattened))
        validated.localizedNames = try localizedNames()
        return validated
    }
}
